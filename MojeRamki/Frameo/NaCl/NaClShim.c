// SPDX-License-Identifier: GPL-3.0-only

#include "NaClShim.h"
#include "tweetnacl.h"
#include <stdlib.h>

// TweetNaCl leaves its random source to the embedding program.
void randombytes(unsigned char *buffer, unsigned long long length) {
    arc4random_buf(buffer, (size_t)length);
}

int nacl_scalarmult(unsigned char *q, const unsigned char *n, const unsigned char *p) {
    return crypto_scalarmult(q, n, p);
}

int nacl_scalarmult_base(unsigned char *q, const unsigned char *n) {
    return crypto_scalarmult_base(q, n);
}

int nacl_box_beforenm(unsigned char *k, const unsigned char *pk, const unsigned char *sk) {
    return crypto_box_beforenm(k, pk, sk);
}

int nacl_box_afternm(unsigned char *c, const unsigned char *m, unsigned long long len,
                     const unsigned char *n, const unsigned char *k) {
    return crypto_box_afternm(c, m, len, n, k);
}

int nacl_box_open_afternm(unsigned char *m, const unsigned char *c, unsigned long long len,
                          const unsigned char *n, const unsigned char *k) {
    return crypto_box_open_afternm(m, c, len, n, k);
}

int nacl_stream_xor(unsigned char *c, const unsigned char *m, unsigned long long len,
                    const unsigned char *n, const unsigned char *k) {
    return crypto_stream_xor(c, m, len, n, k);
}
