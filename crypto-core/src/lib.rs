use aes_gcm::aead::{Aead, KeyInit, OsRng};
use aes_gcm::{Aes256Gcm, Nonce};
use base64::{engine::general_purpose, Engine as _};
use rand::RngCore;

pub struct EncryptedMessage {
    pub ciphertext_b64: String,
    pub nonce_b64: String,
}

/// Generates a random 32-byte session key suitable for AES-256-GCM.
pub fn generate_session_key() -> [u8; 32] {
    let mut key = [0u8; 32];
    OsRng.fill_bytes(&mut key);
    key
}

pub fn encrypt_message(key: &[u8; 32], plaintext: &[u8]) -> Result<EncryptedMessage, String> {
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|e| e.to_string())?;

    let mut nonce_bytes = [0u8; 12];
    OsRng.fill_bytes(&mut nonce_bytes);
    let nonce = Nonce::from_slice(&nonce_bytes);

    let ciphertext = cipher
        .encrypt(nonce, plaintext)
        .map_err(|e| e.to_string())?;

    Ok(EncryptedMessage {
        ciphertext_b64: general_purpose::STANDARD.encode(ciphertext),
        nonce_b64: general_purpose::STANDARD.encode(nonce_bytes),
    })
}

pub fn decrypt_message(
    key: &[u8; 32],
    ciphertext_b64: &str,
    nonce_b64: &str,
) -> Result<Vec<u8>, String> {
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|e| e.to_string())?;

    let nonce_bytes = general_purpose::STANDARD
        .decode(nonce_b64)
        .map_err(|e| e.to_string())?;
    let ciphertext = general_purpose::STANDARD
        .decode(ciphertext_b64)
        .map_err(|e| e.to_string())?;

    let nonce = Nonce::from_slice(&nonce_bytes);
    cipher
        .decrypt(nonce, ciphertext.as_ref())
        .map_err(|e| e.to_string())
}

// C-ABI functions for FFI (e.g. Flutter, Go).

#[no_mangle]
pub extern "C" fn crypto_generate_session_key(out_key: *mut u8, out_len: *mut usize) -> i32 {
    if out_key.is_null() || out_len.is_null() {
        return -1;
    }
    let key = generate_session_key();
    unsafe {
        std::ptr::copy_nonoverlapping(key.as_ptr(), out_key, key.len());
        *out_len = key.len();
    }
    0
}

/// Encrypts UTF-8 message with given 32-byte key.
/// Returns 0 on success, non-zero on error.
#[no_mangle]
pub extern "C" fn crypto_encrypt_message(
    key_ptr: *const u8,
    key_len: usize,
    msg_ptr: *const u8,
    msg_len: usize,
    out_cipher_ptr: *mut u8,
    out_cipher_len: *mut usize,
    out_nonce_ptr: *mut u8,
    out_nonce_len: *mut usize,
) -> i32 {
    if key_ptr.is_null()
        || msg_ptr.is_null()
        || out_cipher_ptr.is_null()
        || out_cipher_len.is_null()
        || out_nonce_ptr.is_null()
        || out_nonce_len.is_null()
    {
        return -1;
    }
    if key_len != 32 {
        return -2;
    }

    let key = unsafe { std::slice::from_raw_parts(key_ptr, key_len) };
    let msg = unsafe { std::slice::from_raw_parts(msg_ptr, msg_len) };
    let mut key_arr = [0u8; 32];
    key_arr.copy_from_slice(key);

    match encrypt_message(&key_arr, msg) {
        Ok(enc) => unsafe {
            let cipher_bytes = enc.ciphertext_b64.as_bytes();
            let nonce_bytes = enc.nonce_b64.as_bytes();
            std::ptr::copy_nonoverlapping(cipher_bytes.as_ptr(), out_cipher_ptr, cipher_bytes.len());
            std::ptr::copy_nonoverlapping(nonce_bytes.as_ptr(), out_nonce_ptr, nonce_bytes.len());
            *out_cipher_len = cipher_bytes.len();
            *out_nonce_len = nonce_bytes.len();
            0
        },
        Err(_) => -3,
    }
}


