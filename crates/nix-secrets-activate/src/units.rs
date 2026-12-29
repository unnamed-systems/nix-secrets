use std::{
    collections::HashSet,
    fs::{self, OpenOptions},
    io::{self, BufWriter, Write as _},
    os::unix::fs::OpenOptionsExt as _,
    path::Path,
    process::{Command, Stdio},
};

use eyre::bail;
use nix_secrets_core::Result;

#[derive(Clone, Copy)]
pub enum Verb {
    Restart,
    Reload,
}

#[derive(Clone, Copy)]
pub enum Backend {
    Systemctl,
    Initctl,
}

/// `initctl -q status` exits 0 only if the service is running.
/// A plain `initctl restart` would start a stopped service instead.
fn service_running(service: &str) -> bool {
    Command::new("initctl")
        .args(["-q", "status", service])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|status| status.success())
}

fn run_command(command: &mut Command, failure: &str) -> Result<()> {
    let status = command
        .stdout(Stdio::from(io::stderr()))
        .stderr(Stdio::inherit())
        .status()?;

    if !status.success() {
        bail!("{failure}");
    }

    Ok(())
}

pub fn run_units<S: ::std::hash::BuildHasher>(
    backend: Backend,
    verb: Verb,
    units: &HashSet<String, S>,
) -> Result<()> {
    if units.is_empty() {
        return Ok(());
    }

    let mut units: Vec<&String> = units.iter().collect();
    units.sort();

    let (tool, verb_str) = match (backend, verb) {
        (Backend::Systemctl, Verb::Restart) => ("systemctl", "try-restart"),
        (Backend::Systemctl, Verb::Reload) => ("systemctl", "try-reload-or-restart"),
        (Backend::Initctl, Verb::Restart) => ("initctl", "restart"),
        (Backend::Initctl, Verb::Reload) => ("initctl", "reload"),
    };

    info!(
        "Executing {verb_str} using {tool} for units: `{}`",
        units
            .iter()
            .map(|unit| unit.as_str())
            .collect::<Vec<_>>()
            .join(", ")
    );

    match backend {
        Backend::Systemctl => run_command(
            Command::new("systemctl")
                .arg("--no-block")
                .arg(verb_str)
                .args(units.iter().copied()),
            "Failed to run systemctl",
        ),
        Backend::Initctl => {
            for service in units {
                if !service_running(service) {
                    info!(
                        "Skipping {verb_str} for finit service `{service}`: not running (or finit not started yet)"
                    );
                    continue;
                }

                run_command(
                    Command::new("initctl").arg(verb_str).arg(service),
                    &format!("Failed to run initctl {verb_str} for service `{service}`"),
                )?;
            }

            Ok(())
        }
    }
}

pub fn append_units<S: ::std::hash::BuildHasher>(
    units: &HashSet<String, S>,
    path: &Path,
) -> io::Result<()> {
    if units.is_empty() {
        return Ok(());
    }

    info!(
        "Appending to {} using activation scripts: `{}`",
        path.display(),
        units
            .iter()
            .map(std::string::String::as_str)
            .collect::<Vec<_>>()
            .join(", ")
    );

    path.parent().map_or(Ok(()), fs::create_dir_all)?;

    let file = OpenOptions::new()
        .create(true)
        .append(true)
        .mode(0o600)
        .open(path)?;

    let mut writer = BufWriter::new(file);
    for unit in units {
        writeln!(writer, "{unit}")?;
    }
    writer.flush()
}
