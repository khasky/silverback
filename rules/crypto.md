---
description: "Hashing, encryption, signing, tokens, keys."
trigger: model_decision
---

# Applied cryptography

Read this when code hashes, encrypts, signs, or generates anything security-bearing: passwords, tokens, sessions, signatures, encrypted fields.

- Never implement a primitive, a mode, or a protocol yourself. Use libsodium, the platform's audited API (`crypto` in Node.js, `cryptography` in Python, Web Crypto in browsers), or a maintained wrapper — "we only wrote the padding" is how it breaks.
- Banned in a security role: MD5 and SHA-1 (signatures, tokens, integrity), ECB mode, a static or reused IV/nonce, and any non-cryptographic RNG (`Math.random`, `rand()`, `System.currentTimeMillis` as a seed). MD5 for a cache key or file dedup is fine — the role decides, not the function.
- Prefer Argon2id for new passwords where permitted. Use a maintained implementation with a unique random salt, benchmark memory and time costs under concurrent load, and rehash on successful login as parameters change. Password policy lives in `rules/backend-security.md`.
- Legacy bcrypt implementations may truncate or reject inputs over 72 bytes. Test byte boundaries including multibyte characters. Never silently truncate or concatenate credentials.
- Preserve the known legacy verification scheme during migration. Require a verified reset for ambiguous truncated credentials before binding a new hash.
- Random values that matter (tokens, session ids, salts, nonces, reset codes) come from the CSPRNG: `crypto.randomBytes`, `secrets.token_urlsafe`, `crypto/rand`, `SecureRandom`. Name the entropy in bits when reviewing: ≥128 for anything guessable offline.
- Use a library's constant-time comparison for fixed-size secret values and MACs. Verify signatures with the algorithm's verification API.
- The constant-time call is necessary, not sufficient: an early `if len(a) != len(b): return False`, a secret-dependent branch, or a lookup indexed by secret bytes leaks the same information one line above the safe compare. Never hand-roll the loop either — the optimizer is allowed to turn a branch-free source loop into a branching binary; use the vetted primitive so the guarantee survives compilation.
- Overwrite secret buffers when the operation ends, with a call the compiler may not elide (`zeroize`, `explicit_bzero`, `SecureZeroMemory`) — a plain loop over a buffer that is never read again is a dead store the optimizer deletes. In a garbage-collected runtime this is unachievable, so state the limit instead of faking it: keep the secret short-lived, never copy it into an immutable string, and keep it out of anything that gets serialized, logged, or attached to an error.
- Use a maintained authenticated encryption API such as AES-GCM or XChaCha20-Poly1305. Follow its nonce generation rules and ensure uniqueness under each key. Reject unauthenticated plaintext.
- JWT: pin the expected algorithm on verify and reject `alg: none` and any algorithm switch (HS/RS confusion is a full auth bypass); verify `exp`, `iss`, and `aud`, not just the signature. Prefer an opaque session id over a JWT when you control both ends.
- Design key rotation in from the start: a key id travels with the ciphertext/token so old material decrypts while new material is written under the new key. A scheme with no rotation path becomes unrotatable exactly when it is compromised.
- Encrypt data at rest with envelope encryption: a KMS or HSM holds the key-encryption key and never hands it out, the service requests a per-record data key, and only the wrapped data key is stored next to the ciphertext. Rotation then re-wraps data keys instead of re-encrypting the whole table.
- Keys live in a secrets manager or env, never in source, and never in the same store as the data they protect (core Security rule).
- Store token hashes, not tokens (`rules/backend-security.md`); a leaked table then yields nothing replayable.
- TLS is the transport floor: 1.2 minimum, certificate validation never disabled "for local dev" in shared code — gate it behind an explicit local-only flag or fix the local trust store; adding that flag is the user's call (`rules/backend-security.md`).
- Certificate pinning is a client-side control that needs a rotation path shipped before the pin, or renewal day becomes an outage; ship a backup pin with it.
- On a client device, secrets and tokens live in the OS credential store (keystore, keychain, credential manager) under the strictest access class the feature allows, never in preferences, a plain file or a local database. A local unlock (biometric, PIN) releases a key from that store; a boolean in app code is what a patched build flips.
