// SPDX-License-Identifier: GPL-3.0-only
//
// TweetNaCl names its functions through macros, which Swift cannot import.
// These wrappers give the few primitives the app needs importable names.

#ifndef NACL_SHIM_H
#define NACL_SHIM_H

int nacl_scalarmult(unsigned char *q, const unsigned char *n, const unsigned char *p);
int nacl_scalarmult_base(unsigned char *q, const unsigned char *n);
int nacl_box_beforenm(unsigned char *k, const unsigned char *pk, const unsigned char *sk);

/// NaCl padding applies: `m` starts with 32 zero bytes, `c` with 16.
int nacl_box_afternm(unsigned char *c, const unsigned char *m, unsigned long long len,
                     const unsigned char *n, const unsigned char *k);
int nacl_box_open_afternm(unsigned char *m, const unsigned char *c, unsigned long long len,
                          const unsigned char *n, const unsigned char *k);

/// XSalsa20 with a 24-byte nonce.
int nacl_stream_xor(unsigned char *c, const unsigned char *m, unsigned long long len,
                    const unsigned char *n, const unsigned char *k);

#endif
