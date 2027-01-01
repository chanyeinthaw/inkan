//! Crypto for the vault, as `docs/format.md` describes it. Changing anything here makes existing vaults unreadable.

use crate::{ERR_CRYPTO, Failure, reply, slice, utf8};
use bip39::{Language, Mnemonic};
use chacha20poly1305::aead::{Aead, Payload};
use chacha20poly1305::{KeyInit, XChaCha20Poly1305, XNonce};
use ed25519_dalek::{Signer, SigningKey, VerifyingKey};
use hkdf::Hkdf;
use ml_dsa::MlDsa65;
use ml_kem::{Decapsulate, KeyExport, MlKem768};
use sha2::{Digest, Sha256};
use x25519_dalek::{PublicKey, StaticSecret};
use zeroize::Zeroizing;

const BOX_SECRET: usize = 32 + 64;
const BOX_PUBLIC: usize = 32 + KEM_PUBLIC;
const KEM_PUBLIC: usize = 1184;
const KEM_CIPHERTEXT: usize = 1088;
const SIGN_SECRET: usize = 32 + 32;
const SIGN_PUBLIC: usize = 32 + 1952;
const SIGNATURE: usize = 64 + 3309;
const LOCK_VERSION: u8 = 1;
const LOCK_HEAD: usize = 1 + 32 + KEM_CIPHERTEXT;

fn failed(message: &str) -> Failure {
    Failure::new(ERR_CRYPTO, message)
}

fn random<const N: usize>() -> Result<[u8; N], Failure> {
    let mut out = [0; N];
    getrandom::fill(&mut out).map_err(|_| failed("no randomness"))?;
    Ok(out)
}

fn hkdf(ikm: &[u8], info: &[u8], out: &mut [u8]) -> Result<(), Failure> {
    Hkdf::<Sha256>::new(None, ikm).expand(info, out).map_err(|_| failed("key derivation failed"))
}

/// The two parts of a key, whose sizes were checked by `whole`.
fn part<const N: usize>(bytes: &[u8]) -> Result<[u8; N], Failure> {
    bytes.try_into().map_err(|_| failed("invalid key length"))
}

fn whole(bytes: &[u8], size: usize) -> Result<&[u8], Failure> {
    if bytes.len() == size { Ok(bytes) } else { Err(failed("invalid key length")) }
}

fn cipher(key: &[u8]) -> Result<XChaCha20Poly1305, Failure> {
    XChaCha20Poly1305::new_from_slice(key).map_err(|_| failed("invalid key length"))
}

struct BoxSecret {
    x25519: StaticSecret,
    kem: ml_kem::DecapsulationKey<MlKem768>,
}

fn box_secret(bytes: &[u8]) -> Result<BoxSecret, Failure> {
    let bytes = whole(bytes, BOX_SECRET)?;
    let seed = Zeroizing::new(part::<64>(&bytes[32..])?);
    Ok(BoxSecret {
        x25519: StaticSecret::from(part::<32>(&bytes[..32])?),
        kem: ml_kem::DecapsulationKey::from_seed((*seed).into()),
    })
}

fn lock_key(kem: &[u8], x25519: &[u8], epk: &[u8], ct: &[u8], recipient: &[u8]) -> Result<Zeroizing<[u8; 32]>, Failure> {
    let ikm = Zeroizing::new([kem, x25519].concat());
    let mut key = Zeroizing::new([0; 32]);
    hkdf(&ikm, &[b"inkan-v1 lock", epk, ct, recipient].concat(), key.as_mut())?;
    Ok(key)
}

fn lock(public: &[u8], data: &[u8], context: &[u8]) -> Result<Vec<u8>, Failure> {
    let public = whole(public, BOX_PUBLIC)?;
    let kem_public: ml_kem::Key<ml_kem::EncapsulationKey<MlKem768>> = part::<KEM_PUBLIC>(&public[32..])?.into();
    let kem = ml_kem::EncapsulationKey::<MlKem768>::new(&kem_public).map_err(|_| failed("invalid public key"))?;
    let once = StaticSecret::from(random::<32>()?);
    let epk = PublicKey::from(&once);
    let shared = once.diffie_hellman(&PublicKey::from(part::<32>(&public[..32])?));
    if !shared.was_contributory() {
        return Err(failed("invalid public key"));
    }
    let (ct, kem_shared) = kem.encapsulate_deterministic(&random::<32>()?.into());
    let key = lock_key(&kem_shared, shared.as_bytes(), epk.as_bytes(), &ct, &public[..32])?;
    // The key is used once, so the nonce may be constant.
    let sealed = cipher(key.as_ref())?
        .encrypt(&XNonce::default(), Payload { msg: data, aad: context })
        .map_err(|_| failed("encryption failed"))?;
    Ok([&[LOCK_VERSION], epk.as_bytes().as_slice(), &ct, &sealed].concat())
}

fn unlock(secret: &[u8], lock: &[u8], context: &[u8]) -> Result<Vec<u8>, Failure> {
    if lock.len() < LOCK_HEAD || lock[0] != LOCK_VERSION {
        return Err(failed("decryption failed"));
    }
    let secret = box_secret(secret)?;
    let (epk, ct) = (&lock[1..33], &lock[33..LOCK_HEAD]);
    let shared = secret.x25519.diffie_hellman(&PublicKey::from(part::<32>(epk)?));
    let kem_shared = secret.kem.decapsulate(&part::<KEM_CIPHERTEXT>(ct)?.into());
    let key = lock_key(&kem_shared, shared.as_bytes(), epk, ct, PublicKey::from(&secret.x25519).as_bytes())?;
    cipher(key.as_ref())?
        .decrypt(&XNonce::default(), Payload { msg: &lock[LOCK_HEAD..], aad: context })
        .map_err(|_| failed("decryption failed"))
}

fn seal(key: &[u8], data: &[u8], header: &[u8]) -> Result<Vec<u8>, Failure> {
    let nonce = random::<24>()?;
    let sealed = cipher(key)?
        .encrypt(&XNonce::from(nonce), Payload { msg: data, aad: header })
        .map_err(|_| failed("encryption failed"))?;
    Ok([nonce.as_slice(), &sealed].concat())
}

fn open(key: &[u8], sealed: &[u8], header: &[u8]) -> Result<Vec<u8>, Failure> {
    let (nonce, msg) = sealed.split_first_chunk::<24>().ok_or_else(|| failed("decryption failed"))?;
    cipher(key)?
        .decrypt(&XNonce::from(*nonce), Payload { msg, aad: header })
        .map_err(|_| failed("decryption failed"))
}

fn signed_text(domain: &[u8], text: &[u8]) -> Vec<u8> {
    [b"inkan-v1 ", domain, &[0], text].concat()
}

struct SignSecret {
    ed25519: SigningKey,
    dsa: ml_dsa::SigningKey<MlDsa65>,
}

fn sign_secret(bytes: &[u8]) -> Result<SignSecret, Failure> {
    let bytes = whole(bytes, SIGN_SECRET)?;
    Ok(SignSecret {
        ed25519: SigningKey::from_bytes(&part::<32>(&bytes[..32])?),
        dsa: ml_dsa::SigningKey::from_seed(&part::<32>(&bytes[32..])?.into()),
    })
}

fn sign(secret: &[u8], domain: &[u8], text: &[u8]) -> Result<Vec<u8>, Failure> {
    let secret = sign_secret(secret)?;
    let message = signed_text(domain, text);
    let dsa = secret.dsa.expanded_key().sign_deterministic(&message, &[]).map_err(|_| failed("signing failed"))?;
    Ok([secret.ed25519.sign(&message).to_bytes().as_slice(), &dsa.encode()].concat())
}

fn verify(public: &[u8], domain: &[u8], text: &[u8], signature: &[u8]) -> Result<(), Failure> {
    let bad = || failed("the signature is not valid");
    let public = whole(public, SIGN_PUBLIC)?;
    if signature.len() != SIGNATURE {
        return Err(bad());
    }
    let message = signed_text(domain, text);
    let ed25519 = VerifyingKey::from_bytes(&part::<32>(&public[..32])?).map_err(|_| bad())?;
    ed25519.verify_strict(&message, &ed25519_dalek::Signature::from_bytes(&part::<64>(&signature[..64])?)).map_err(|_| bad())?;
    let dsa = ml_dsa::VerifyingKey::<MlDsa65>::decode(&part::<1952>(&public[32..])?.into());
    let signature = ml_dsa::Signature::<MlDsa65>::decode(&part::<3309>(&signature[64..])?.into()).ok_or_else(bad)?;
    if dsa.verify_with_context(&message, &[], &signature) { Ok(()) } else { Err(bad()) }
}

fn phrase(text: &[u8]) -> Result<Mnemonic, Failure> {
    let words = utf8(text)?.split_whitespace().map(str::to_lowercase).collect::<Vec<_>>().join(" ");
    Mnemonic::parse_in(Language::English, words).map_err(|e| match e {
        bip39::Error::BadWordCount(_) => failed("A recovery phrase has 12, 15, 18, 21 or 24 words"),
        bip39::Error::UnknownWord(at) => failed(&format!("Word {} is not in the word list", at + 1)),
        bip39::Error::InvalidChecksum => failed("These words do not belong together. Check them and their order"),
        _ => failed("This is not a recovery phrase"),
    })
}

/// 12 new words.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_phrase_new() -> u64 {
    reply(|| {
        let entropy = Zeroizing::new(random::<16>()?);
        let phrase = Mnemonic::from_entropy_in(Language::English, entropy.as_ref()).map_err(|e| failed(&e.to_string()))?;
        Ok(phrase.to_string().into_bytes())
    })
}

/// Every word a phrase can have, one per line.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_phrase_words() -> u64 {
    reply(|| Ok(Language::English.word_list().join("\n").into_bytes()))
}

/// The vault secret, then the owner secret.
///
/// # Safety
/// `text` must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_phrase_secrets(text: *const u8, len: usize) -> u64 {
    let text = unsafe { slice(text, len) };
    reply(|| {
        let seed = Zeroizing::new(phrase(text)?.to_seed(""));
        let mut out = vec![0; BOX_SECRET + SIGN_SECRET];
        hkdf(seed.as_ref(), b"inkan-v1 x25519", &mut out[..32])?;
        hkdf(seed.as_ref(), b"inkan-v1 ml-kem-768", &mut out[32..96])?;
        hkdf(seed.as_ref(), b"inkan-v1 ed25519", &mut out[96..128])?;
        hkdf(seed.as_ref(), b"inkan-v1 ml-dsa-65", &mut out[128..])?;
        Ok(out)
    })
}

/// Up to 64 KB.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_random(len: u32) -> u64 {
    reply(|| {
        let mut out = vec![0; len.min(65536) as usize];
        getrandom::fill(&mut out).map_err(|_| failed("no randomness"))?;
        Ok(out)
    })
}

/// A key from a short secret, by Argon2id with 64 MB and 3 passes, which makes guessing slow.
///
/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_slow_key(secret: *const u8, secret_len: usize, salt: *const u8, salt_len: usize) -> u64 {
    let (secret, salt) = unsafe { (slice(secret, secret_len), slice(salt, salt_len)) };
    reply(|| {
        let params = argon2::Params::new(65536, 3, 1, Some(32)).map_err(|e| failed(&e.to_string()))?;
        let mut key = vec![0; 32];
        argon2::Argon2::new(argon2::Algorithm::Argon2id, argon2::Version::V0x13, params)
            .hash_password_into(secret, salt, &mut key)
            .map_err(|e| failed(&e.to_string()))?;
        Ok(key)
    })
}

/// # Safety
/// `data` must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_sha256(data: *const u8, len: usize) -> u64 {
    let data = unsafe { slice(data, len) };
    reply(|| Ok(Sha256::digest(data).to_vec()))
}

/// # Safety
/// `secret` must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_box_public(secret: *const u8, len: usize) -> u64 {
    let secret = unsafe { slice(secret, len) };
    reply(|| {
        let secret = box_secret(secret)?;
        Ok([PublicKey::from(&secret.x25519).as_bytes().as_slice(), &secret.kem.encapsulation_key().to_bytes()].concat())
    })
}

/// # Safety
/// `secret` must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_sign_public(secret: *const u8, len: usize) -> u64 {
    let secret = unsafe { slice(secret, len) };
    reply(|| {
        let secret = sign_secret(secret)?;
        let dsa = secret.dsa.expanded_key().verifying_key().encode();
        Ok([secret.ed25519.verifying_key().as_bytes().as_slice(), &dsa].concat())
    })
}

/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_seal(
    key: *const u8, key_len: usize, data: *const u8, data_len: usize, header: *const u8, header_len: usize,
) -> u64 {
    let (key, data, header) = unsafe { (slice(key, key_len), slice(data, data_len), slice(header, header_len)) };
    reply(|| seal(key, data, header))
}

/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_open(
    key: *const u8, key_len: usize, data: *const u8, data_len: usize, header: *const u8, header_len: usize,
) -> u64 {
    let (key, data, header) = unsafe { (slice(key, key_len), slice(data, data_len), slice(header, header_len)) };
    reply(|| open(key, data, header))
}

/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_lock(
    public: *const u8, public_len: usize, data: *const u8, data_len: usize, context: *const u8, context_len: usize,
) -> u64 {
    let (public, data, context) = unsafe { (slice(public, public_len), slice(data, data_len), slice(context, context_len)) };
    reply(|| lock(public, data, context))
}

/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_unlock(
    secret: *const u8, secret_len: usize, data: *const u8, data_len: usize, context: *const u8, context_len: usize,
) -> u64 {
    let (secret, data, context) = unsafe { (slice(secret, secret_len), slice(data, data_len), slice(context, context_len)) };
    reply(|| unlock(secret, data, context))
}

/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_sign(
    secret: *const u8, secret_len: usize, domain: *const u8, domain_len: usize, text: *const u8, text_len: usize,
) -> u64 {
    let (secret, domain, text) = unsafe { (slice(secret, secret_len), slice(domain, domain_len), slice(text, text_len)) };
    reply(|| sign(secret, domain, text))
}

/// A new P-256 key for a passkey: the secret (32 bytes), then the public point's x and y (32 each).
#[unsafe(no_mangle)]
pub extern "C" fn inkan_passkey_new() -> u64 {
    reply(|| {
        loop {
            let secret = Zeroizing::new(random::<32>()?);
            // Nearly every 32 bytes are a key.
            let Ok(key) = p256::ecdsa::SigningKey::from_slice(secret.as_ref()) else { continue };
            let point = key.verifying_key().to_sec1_point(false);
            return Ok([secret.as_slice(), &point.as_bytes()[1..]].concat());
        }
    })
}

/// ES256: ECDSA over SHA-256, in DER.
///
/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_passkey_sign(secret: *const u8, secret_len: usize, data: *const u8, data_len: usize) -> u64 {
    let (secret, data) = unsafe { (slice(secret, secret_len), slice(data, data_len)) };
    reply(|| {
        let key = p256::ecdsa::SigningKey::from_slice(secret).map_err(|_| failed("invalid key length"))?;
        let signature: p256::ecdsa::Signature = key.sign(data);
        Ok(signature.to_der().as_bytes().to_vec())
    })
}

/// Answers nothing, or fails when either signature is not valid.
///
/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_verify(
    public: *const u8, public_len: usize, domain: *const u8, domain_len: usize, text: *const u8, text_len: usize,
    signature: *const u8, signature_len: usize,
) -> u64 {
    let (public, domain) = unsafe { (slice(public, public_len), slice(domain, domain_len)) };
    let (text, signature) = unsafe { (slice(text, text_len), slice(signature, signature_len)) };
    reply(|| verify(public, domain, text, signature).map(|()| Vec::new()))
}
