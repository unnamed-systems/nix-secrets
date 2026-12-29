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

#[cfg(target_os = "macos")]
use std::os::fd::OwnedFd;

use crate::{
    Result,
    command::{Args, CommandTrait},
    utils::{self, hash_bytes},
};
use age::secrecy::zeroize::Zeroizing;
use clap::Parser;
use clap_complete::ArgValueCompleter;
use eyre::{Context as _, OptionExt as _, ensure, eyre};
use nix::{
    errno::Errno,
    fcntl::{Flock, FlockArg},
    libc,
    sys::stat::{Mode, fchmod},
    unistd::{mkdtemp, unlink},
};
use nix_secrets_core::{
    SECRETS_EXTENSION,
    age::{decrypt_stream, encrypt_stream, get_identities_paths},
    file::{PathBufExt as _, check_secret_name},
    model::ManifestOptions,
};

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

        ensure!(
            storage_path.is_dir(),
            "Storage path `{}` is not a directory",
            storage_path.display()
        );
        ensure!(
            check_secret_name(&secret.name),
            "Secret name `{}` contains illegal path components",
            secret.name
        );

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

    Flock::lock(file, FlockArg::LockExclusiveNonblock)
        .map(SecretFile::Locked)
        .map_err(|(_, errno)| match errno {
            Errno::EWOULDBLOCK => eyre!("The secret `{name}` is already being edited"),
            _ => io::Error::from(errno).into(),
        })
}

fn editor_bin_name(editor_bin: &str) -> &str {
    Path::new(editor_bin)
        .file_name()
        .and_then(OsStr::to_str)
        .unwrap_or(editor_bin)
}

fn supports_fd_editing(editor: &str) -> bool {
    utils::split_editor(editor).is_ok_and(|(bin, _)| {
        matches!(
            editor_bin_name(&bin),
            "vi" | "vim" | "nvim" | "nano" | "emacs" | "emacsclient" | "micro"
        )
    })
}

fn editor_hook(target: &str, editor: &str) -> Result<Zeroizing<Vec<u8>>> {
    let status = get_editor_cmd(target, editor)?
        .status()
        .wrap_err_with(|| format!("Failed to spawn editor `{editor}`"))?;

    ensure!(
        status.success(),
        "Editor `{editor}` exited with a non-zero status code"
    );

    let mut mem_file = OpenOptions::new()
        .read(true)
        .write(true)
        .open(target)
        .wrap_err_with(|| format!("Failed to reopen `{target}`"))?;

    let file_len = mem_file.metadata()?.len();
    let len = usize::try_from(file_len)?;

    let mut updated_data = Zeroizing::new(Vec::with_capacity(len));
    mem_file.read_to_end(&mut updated_data)?;

    mem_file.seek(SeekFrom::Start(0))?;
    io::copy(&mut io::repeat(0).take(file_len), &mut mem_file)?;
    mem_file.flush()?;
    mem_file.set_len(0)?;

    Ok(updated_data)
}

fn get_editor_cmd(target: &str, editor: &str) -> Result<Command> {
    let (editor_bin, args) = utils::split_editor(editor)?;

    let mut cmd = Command::new(&editor_bin);
    cmd.args(args.unwrap_or_default());

    match editor_bin_name(&editor_bin) {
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

    cmd.arg(target);
    Ok(cmd)
}

#[cfg(target_os = "macos")]
fn create_macos_shm(size: usize) -> Result<OwnedFd> {
    use nix::fcntl::OFlag;
    use nix::sys::mman::{shm_open, shm_unlink};
    use nix::unistd::{ftruncate, mkstemp};

    loop {
        let (tmp_fd, temp_path) =
            mkstemp("/tmp/nix-secrets-XXXXXX").wrap_err("Failed to generate shm name")?;
        let _ = unlink(&temp_path);
        drop(tmp_fd);

        let file_name = temp_path
            .file_name()
            .and_then(OsStr::to_str)
            .ok_or_eyre("Invalid filename")?;
        let shm_name = format!("/{file_name}");

        match shm_open(
            shm_name.as_str(),
            OFlag::O_RDWR | OFlag::O_CREAT | OFlag::O_EXCL,
            Mode::S_IRUSR | Mode::S_IWUSR,
        ) {
            Ok(fd) => {
                let _ = shm_unlink(shm_name.as_str());
                if size > 0 {
                    ftruncate(&fd, size.try_into()?).wrap_err("Failed to size shm")?;
                }
                return Ok(fd);
            }
            Err(Errno::EEXIST) => continue,
            Err(err) => return Err(err).wrap_err("Failed to create shm"),
        }
    }
}

#[cfg(target_os = "macos")]
fn setup_macos_ramdisk(min_bytes: usize) -> Result<(PathBuf, String)> {
    let sectors = (min_bytes.saturating_mul(2).max(1024 * 1024)).div_ceil(512);

    let attach_out = Command::new("hdiutil")
        .args(["attach", "-nomount", &format!("ram://{sectors}")])
        .output()
        .wrap_err("Failed to attach ramdisk")?;
    ensure!(
        attach_out.status.success(),
        "Failed to attach ramdisk: {}",
        String::from_utf8_lossy(&attach_out.stderr).trim()
    );

    let dev = String::from_utf8(attach_out.stdout)
        .wrap_err("Invalid device path")?
        .trim()
        .to_owned();

    let res = (|| -> Result<PathBuf> {
        let mount_dir =
            mkdtemp("/tmp/nix-secrets-XXXXXX").wrap_err("Failed to create mountpoint")?;

        let mount_res = (|| -> Result<()> {
            let fmt_ok = Command::new("newfs_hfs")
                .args(["-v", "nix-secrets", &dev])
                .output()
                .is_ok_and(|o| o.status.success());
            ensure!(fmt_ok, "Failed to format ramdisk");

            let mount_path = mount_dir
                .to_str()
                .ok_or_eyre("Failed to parse mount path")?;
            let mount_ok = Command::new("mount")
                .args([
                    "-t",
                    "hfs",
                    "-o",
                    "nobrowse,noatime,nosuid,nodev",
                    &dev,
                    mount_path,
                ])
                .output()
                .is_ok_and(|o| o.status.success());
            ensure!(mount_ok, "Failed to mount ramdisk");

            if let Ok(dir_fd) = File::open(&mount_dir) {
                let _ = fchmod(&dir_fd, Mode::S_IRWXU);
            }
            Ok(())
        })();

        if let Err(err) = mount_res {
            let _ = fs::remove_dir_all(&mount_dir);
            return Err(err);
        }
        Ok(mount_dir)
    })();

    match res {
        Ok(dir) => Ok((dir, dev)),
        Err(err) => {
            let _ = Command::new("hdiutil")
                .args(["detach", &dev, "-force"])
                .output();
            Err(err)
        }
    }
}

fn edit_in_ram(initial_data: &[u8], editor: &str) -> Result<Zeroizing<Vec<u8>>> {
    if supports_fd_editing(editor) {
        #[cfg(target_os = "linux")]
        let fd = {
            use nix::sys::memfd::{MFdFlags, memfd_create};

            memfd_create("nix-secrets-edit", MFdFlags::empty())
                .wrap_err("Failed to create a file descriptor")?
        };

        #[cfg(target_os = "macos")]
        let fd = {
            use nix::fcntl::{FcntlArg, FdFlag, fcntl};

            let fd = create_macos_shm(initial_data.len())?;
            let flags = fcntl(&fd, FcntlArg::F_GETFD)
                .map(FdFlag::from_bits_retain)
                .wrap_err("Failed to get FD flags")?;
            fcntl(&fd, FcntlArg::F_SETFD(flags & !FdFlag::FD_CLOEXEC))
                .wrap_err("Failed to clear FD_CLOEXEC")?;

            fd
        };

        let raw_fd = fd.as_raw_fd();
        let mut mem_file = File::from(fd);
        mem_file
            .write_all(initial_data)
            .wrap_err("Failed to write secret")?;
        mem_file.flush()?;

        #[cfg(target_os = "linux")]
        let target = format!("/proc/self/fd/{raw_fd}");
        #[cfg(target_os = "macos")]
        let target = format!("/dev/fd/{raw_fd}");

        return editor_hook(&target, editor);
    }

    #[cfg(target_os = "linux")]
    let dir = mkdtemp("/dev/shm/nix-secrets-XXXXXX").wrap_err("Failed to create shm temp path")?;

    #[cfg(target_os = "macos")]
    let (dir, dev) = setup_macos_ramdisk(initial_data.len())?;

    let secret_path = dir.join("secret");
    let res = (|| -> Result<Zeroizing<Vec<u8>>> {
        let mut file = OpenOptions::new()
            .read(true)
            .write(true)
            .create_new(true)
            .mode(0o600)
            .custom_flags(libc::O_NOFOLLOW)
            .open(&secret_path)
            .wrap_err("Failed to create secret")?;

        let _ = fchmod(&file, Mode::S_IRUSR | Mode::S_IWUSR);
        file.write_all(initial_data)
            .wrap_err("Failed to write secret")?;
        drop(file);

        let target = secret_path.to_str().ok_or_eyre("Failed to parse path")?;
        editor_hook(target, editor)
    })();

    let _ = unlink(&secret_path);

    #[cfg(target_os = "macos")]
    let _ = Command::new("hdiutil")
        .args(["detach", &dev, "-force"])
        .output();

    let _ = fs::remove_dir_all(&dir);
    res
}
