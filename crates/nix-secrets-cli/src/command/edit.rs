use std::{
    env,
    ffi::OsStr,
    fs::{self, File, OpenOptions},
    io::{self, IsTerminal as _, Read as _, Seek as _, SeekFrom, Write as _},
    ops::{Deref, DerefMut},
    os::{fd::AsRawFd as _, unix::fs::OpenOptionsExt as _},
    path::{Path, PathBuf},
    process::Command,
};

use crate::{
    Result,
    command::{Args, CommandTrait},
    utils::{self, hash_bytes},
};
use age::secrecy::zeroize::Zeroizing;
use clap::Parser;
use clap_complete::ArgValueCompleter;
use eyre::{Context as _, OptionExt as _, bail, ensure, eyre};
use nix::{
    errno::Errno,
    fcntl::{Flock, FlockArg},
    libc,
};
use nix_secrets_core::{
    SECRETS_EXTENSION,
    age::{decrypt_stream, encrypt_stream, get_identities_paths},
    file::{PathBufExt as _, check_secret_name},
    model::ManifestOptions,
};
use tracing::{info, trace};

enum SecretFile {
    Locked(Flock<File>),
    Unlocked(File),
}

impl Deref for SecretFile {
    type Target = File;

    fn deref(&self) -> &Self::Target {
        match self {
            Self::Locked(flock) => flock,
            Self::Unlocked(file) => file,
        }
    }
}

impl DerefMut for SecretFile {
    fn deref_mut(&mut self) -> &mut Self::Target {
        match self {
            Self::Locked(flock) => flock,
            Self::Unlocked(file) => file,
        }
    }
}

#[derive(Parser, PartialEq, Eq, Debug)]
/// Edit an encrypted secret in $EDITOR
pub struct EditCommand {
    /// Name of the secret to edit
    #[arg(value_name = "SECRET", add = ArgValueCompleter::new(|v: &std::ffi::OsStr| utils::complete_secrets(v, false)))]
    name: String,

    /// Forcefully edit secret even if another process is using it
    #[arg(long)]
    force: bool,
}

impl CommandTrait for EditCommand {
    fn execute(&self, root: &Args) -> Result<()> {
        let manifest = utils::eval_manifest(root, &ManifestOptions::default())?;

        let secret = manifest
            .secrets
            .into_iter()
            .find(|s| s.name.eq(&self.name))
            .ok_or_else(|| {
                eyre!(
                    "Secret `{}` is not present in the Nix configuration",
                    self.name
                )
            })?;

        let storage_path = root
            .storage
            .as_ref()
            .or(secret.storage_path.as_ref())
            .or(manifest.storage_path.as_ref())
            .ok_or_eyre("No storage path provided")?;

        if !storage_path.is_dir() {
            bail!(
                "Storage path `{}` is not a directory",
                storage_path.display()
            );
        }

        if !check_secret_name(&secret.name) {
            bail!(
                "Secret name `{}` contains illegal path components",
                secret.name
            );
        }

        let resulting_path = storage_path
            .join(&self.name)
            .append_extension(SECRETS_EXTENSION);

        let parent = resulting_path.parent().ok_or_eyre("Secret has no parent")?;
        trace!("Ensuring parent directory {parent:?} exists");
        fs::create_dir_all(parent)
            .wrap_err_with(|| eyre!("Failed to create secret parent directory ({parent:?})"))?;

        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .mode(0o600)
            .custom_flags(libc::O_NOFOLLOW)
            .open(&resulting_path)
            .wrap_err_with(|| format!("Failed to open `{}`", resulting_path.display()))?;

        let mut locked_file = open_secret_file(file, &secret.name, self.force)?;

        let mut decrypted = Zeroizing::new(Vec::new());
        let has_existing_content = locked_file.metadata()?.len() > 0;

        if has_existing_content {
            trace!("Secret already exists, editing");
            let identity_paths: Vec<PathBuf> =
                manifest.identity_paths.iter().map(PathBuf::from).collect();
            let identities = get_identities_paths(&identity_paths)?;

            decrypt_stream(
                &mut *locked_file,
                &mut *decrypted,
                &identities,
                secret.trim_trailing_newline.secret,
            )
            .wrap_err_with(|| format!("Failed to decrypt `{}`", resulting_path.display()))?;
        } else {
            trace!("Secret does not exist, creating");
        }

        let pre_edit_hash = hash_bytes(&decrypted)?;

        let editor = env::var("EDITOR").unwrap_or_else(|_| "vi".to_string());
        let is_stdin = utils::is_stdin(&editor) || !io::stdin().is_terminal();
        let edit_result = if is_stdin {
            let mut buf = Zeroizing::new(Vec::new());
            io::stdin()
                .read_to_end(&mut buf)
                .wrap_err("Failed to read secret from stdin")
                .map(|_| buf)
        } else {
            edit_in_ram(&decrypted, &editor)
        };

        let updated = match edit_result {
            Ok(data) => data,
            Err(err) => {
                if !has_existing_content {
                    let _ = fs::remove_file(&resulting_path);
                }
                return Err(err);
            }
        };

        if !has_existing_content && updated.is_empty() {
            let _ = fs::remove_file(&resulting_path);
            info!("Secret `{}` is empty, exiting", secret.name);
            return Ok(());
        }

        let post_edit_hash = hash_bytes(&updated)?;

        if has_existing_content && pre_edit_hash == post_edit_hash {
            info!(
                "Secret `{}` wasn't changed, skipping re-encryption",
                secret.name
            );
            info!("Done");
            return Ok(());
        }

        let mut encrypted_buf = Vec::new();
        encrypt_stream(updated.as_slice(), &mut encrypted_buf, &secret.recipients)
            .wrap_err("Failed to encrypt updated secret")?;

        locked_file.seek(SeekFrom::Start(0))?;
        locked_file.write_all(&encrypted_buf)?;
        locked_file.set_len(encrypted_buf.len().try_into()?)?;
        locked_file.sync_all()?;

        info!("Done");
        Ok(())
    }
}

fn open_secret_file(file: File, name: &str, force: bool) -> Result<SecretFile> {
    if force {
        warn!("Force bypassing lock for secret `{name}`");
        return Ok(SecretFile::Unlocked(file));
    }

    let locked = Flock::lock(file, FlockArg::LockExclusiveNonblock).map_err(|(_, errno)| {
        if errno == Errno::EWOULDBLOCK {
            eyre!("The secret `{name}` is already being edited")
        } else {
            io::Error::from(errno).into()
        }
    })?;

    Ok(SecretFile::Locked(locked))
}

fn editor_hook(mut mem_file: &mut File, fd_path: &str, editor: &str) -> Result<Zeroizing<Vec<u8>>> {
    let status = get_editor_cmd(fd_path, editor)?
        .status()
        .wrap_err_with(|| format!("Failed to spawn editor `{editor}`"))?;

    ensure!(
        status.success(),
        "Editor `{editor}` exited with a non-zero status code"
    );

    let file_len = mem_file.metadata()?.len();
    let len = usize::try_from(file_len)?;
    mem_file.seek(SeekFrom::Start(0))?;
    let mut updated_data = Zeroizing::new(Vec::with_capacity(len));
    mem_file.read_to_end(&mut updated_data)?;

    mem_file.seek(SeekFrom::Start(0))?;
    io::copy(&mut io::repeat(0).take(file_len), &mut mem_file)?;
    mem_file.flush()?;
    mem_file.set_len(0)?;

    Ok(updated_data)
}

fn get_editor_cmd(fd_path: &str, editor: &str) -> Result<Command> {
    let (editor_bin, args) = utils::split_editor(editor)?;

    let bin_name = Path::new(&editor_bin)
        .file_name()
        .and_then(OsStr::to_str)
        .unwrap_or(&editor_bin);

    let mut cmd = Command::new(&editor_bin);
    cmd.args(args.unwrap_or_default());

    match bin_name {
        "vi" | "vim" | "nvim" => {
            cmd.args(["-n", "-i", "NONE", "+set nobackup nowritebackup noundofile"]);
        }
        "nano" => {
            cmd.arg("--restricted");
        }
        "emacs" | "emacsclient" => {
            cmd.args([
                "--eval",
                "(setq make-backup-files nil auto-save-default nil create-lockfiles nil)",
            ]);
        }
        "micro" => {
            cmd.args(["-backup", "false", "-autosave", "0"]);
        }
        _ => {}
    }

    let program = cmd.get_program().to_string_lossy();
    let args: Vec<_> = cmd.get_args().map(|arg| arg.to_string_lossy()).collect();
    info!("Using editor: `{} {}`", program, args.join(" "));

    cmd.arg(fd_path);
    Ok(cmd)
}

fn edit_in_ram(initial_data: &[u8], editor: &str) -> Result<Zeroizing<Vec<u8>>> {
    #[cfg(target_os = "linux")]
    {
        use nix::sys::memfd::{MFdFlags, memfd_create};

        let owned_fd = memfd_create("nix-secrets-edit", MFdFlags::empty())
            .wrap_err("Failed to create a file descriptor")?;

        let raw_fd = owned_fd.as_raw_fd();
        let mut mem_file = File::from(owned_fd);

        mem_file.write_all(initial_data)?;
        mem_file.flush()?;

        let fd_path = format!("/proc/self/fd/{raw_fd}");
        editor_hook(&mut mem_file, &fd_path, editor)
    }
    #[cfg(target_os = "macos")]
    {
        use nix::{
            fcntl::{FcntlArg, FdFlag, fcntl},
            unistd::{mkstemp, unlink},
        };

        let (owned_fd, temp_path) =
            mkstemp("/tmp/nix-secrets-edit.XXXXXX").wrap_err("Failed to create temporary file")?;

        let _ = unlink(&temp_path);

        let flags = fcntl(&owned_fd, FcntlArg::F_GETFD)
            .map(FdFlag::from_bits_retain)
            .wrap_err("Failed to get FD flags")?;
        fcntl(&owned_fd, FcntlArg::F_SETFD(flags & !FdFlag::FD_CLOEXEC))
            .wrap_err("Failed to clear FD_CLOEXEC")?;

        let raw_fd = owned_fd.as_raw_fd();
        let mut mem_file = File::from(owned_fd);

        mem_file.write_all(initial_data)?;
        mem_file.flush()?;

        let fd_path = format!("/dev/fd/{raw_fd}");
        editor_hook(&mut mem_file, &fd_path, editor)
    }
}
