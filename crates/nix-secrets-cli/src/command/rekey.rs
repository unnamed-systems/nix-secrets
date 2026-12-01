use std::{
    collections::{HashMap, HashSet},
    io::Write as _,
    path::PathBuf,
};

use age::cli_common::file_io::{InputReader, OutputFormat, OutputWriter};
use clap_complete::ArgValueCompleter;
use eyre::{Context as _, Ok, OptionExt as _, bail, ensure};
use nix_secrets_core::{
    SECRETS_EXTENSION,
    age::{get_identities_paths, rekey_stream},
    file::{PathBufExt as _, check_secret_name},
    model::{ManifestOptions, Secret},
};

use crate::{
    Result,
    command::{Args, CommandTrait},
    utils::{self},
};
use clap::Parser;

#[derive(Parser, PartialEq, Eq, Debug)]
/// Rekey all or selected encrypted secrets
pub struct RekeyCommand {
    /// Secrets to rekey (rekeys all secrets when empty)
    #[arg(value_name = "SECRET", add = ArgValueCompleter::new(|v: &std::ffi::OsStr| utils::complete_secrets(v, false)), conflicts_with = "all", required_unless_present = "all")]
    secrets: Vec<String>,

    /// Rekey all secrets
    #[arg(short = 'a', long)]
    all: bool,
}

impl CommandTrait for RekeyCommand {
    fn execute(&self, root: &Args) -> Result<()> {
        let manifest = utils::eval_manifest(root, &ManifestOptions::default())?;

        let mut requested = self.secrets.iter().collect::<HashSet<_>>();
        let secrets: Vec<Secret> = manifest
            .secrets
            .into_iter()
            .filter(|s| requested.remove(&s.name) || self.all)
            .collect();

        if let Some(missing) = self.secrets.iter().find(|name| requested.contains(name)) {
            bail!("Secret `{missing}` is not present in the Nix configuration");
        }

        ensure!(
            !secrets.is_empty(),
            "No secrets found in the Nix configuration to rekey"
        );

        let secret_paths: HashMap<&Secret, String> = secrets
            .iter()
            .map(|s| {
                if !check_secret_name(&s.name) {
                    bail!("Secret name `{}` contains illegal path components", s.name)
                }

                let storage_path = root
                    .storage
                    .as_ref()
                    .or(s.storage_path.as_ref())
                    .or(manifest.storage_path.as_ref())
                    .ok_or_eyre("No storage path provided")?;

                ensure!(
                    storage_path.is_dir(),
                    "Storage path `{}` is not a directory",
                    storage_path.display()
                );

                let path_str = storage_path
                    .join(&s.name)
                    .append_extension(SECRETS_EXTENSION)
                    .into_os_string()
                    .into_string()
                    .map_err(|e| eyre::eyre!("Secret path contains invalid Unicode: {e:?}"))?;

                Ok((s, path_str))
            })
            .collect::<eyre::Result<_>>()?;

        let identity_paths: Vec<PathBuf> = manifest
            .identity_paths
            .into_iter()
            .map(PathBuf::from)
            .collect();
        let identities = get_identities_paths(&identity_paths)?;

        let rekeyed: HashMap<&Secret, Vec<u8>> = secrets
            .iter()
            .map(|s| {
                let path_str = secret_paths.get(&s);
                trace!(
                    "Reading secret `{}` ({})",
                    &s.name,
                    path_str.map_or("path", AsRef::as_ref)
                );

                let mut plaintext_buffer = Vec::new();
                let input_reader = InputReader::new(path_str.map(ToString::to_string))
                    .wrap_err_with(|| format!("Failed to open the secret `{}`", s.name))?;
                rekey_stream(
                    input_reader,
                    &mut plaintext_buffer,
                    &identities,
                    &s.recipients,
                )
                .wrap_err_with(|| format!("Failed to rekey the secret `{}`", s.name))?;

                info!("Successfully rekeyed secret `{}`", &s.name);
                Ok((s, plaintext_buffer))
            })
            .collect::<eyre::Result<_>>()?;

        trace!("Rekeyed all secrets, writing");

        #[expect(clippy::iter_over_hash_type, reason = "We don't care about order here")]
        for (secret, rekey) in rekeyed {
            let mut writer = OutputWriter::new(
                secret_paths.get(secret).cloned(),
                true,
                OutputFormat::Text,
                0o644,
                false,
            )
            .wrap_err_with(|| format!("Failed to open the secret `{}` for writing", secret.name))?;
            writer
                .write_all(&rekey)
                .wrap_err_with(|| format!("Failed to write the secret `{}`", secret.name))?; // TODO: atomic
        }

        info!("Done");

        Ok(())
    }
}
