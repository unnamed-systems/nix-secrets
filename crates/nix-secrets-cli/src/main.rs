#[macro_use]
extern crate tracing;

use nix_secrets_core::{Result, model::ModuleSystem};

use clap::CommandFactory;
use clap_complete::CompleteEnv;
use eyre::Ok;

use crate::command::Args;

pub(crate) mod command;
pub(crate) mod utils;

#[cfg(target_os = "macos")]
pub static DEFAULT_MODULE_SYSTEM: ModuleSystem = ModuleSystem::NixDarwin;

#[cfg(target_os = "linux")]
pub static DEFAULT_MODULE_SYSTEM: ModuleSystem = ModuleSystem::Nixos;

fn main() -> Result<()> {
    CompleteEnv::with_factory(Args::command).complete();

    if let Err(err) = Args::run() {
        #[cfg(debug_assertions)]
        {
            eprintln!("{err:?}");
        }

        #[cfg(not(debug_assertions))]
        {
            for cause in err.chain() {
                error!("{cause}");
            }
        }
        std::process::exit(1);
    }

    Ok(())
}
