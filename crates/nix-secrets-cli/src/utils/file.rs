use eyre::Result;
use sha2::{Digest, Sha256};
use std::io;

pub fn hash_reader<R: io::Read>(reader: &mut R) -> Result<Vec<u8>> {
    let mut hasher = Sha256::new();
    io::copy(reader, &mut hasher)?;
    Ok(hasher.finalize().to_vec())
}

pub fn hash_bytes(bytes: &[u8]) -> Result<Vec<u8>> {
    hash_reader(&mut io::Cursor::new(bytes))
}
