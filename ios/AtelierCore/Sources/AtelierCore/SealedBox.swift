import CryptoKit
import Foundation

/// Chiffrement NaCl `crypto_box_seal` (X25519 + Blake2b-24 + XSalsa20-Poly1305) en Swift pur,
/// requis par l'API GitHub Actions Secrets (`PUT /actions/secrets/{name}`).
public enum SealedBox {
    public enum Error: Swift.Error, Equatable {
        case invalidPublicKey
    }

    /// Chiffre `message` avec la clé publique Curve25519 `recipientPublicKey` (32 octets).
    public static func seal(_ message: Data, recipientPublicKey: Data) throws -> Data {
        guard recipientPublicKey.count == 32 else { throw Error.invalidPublicKey }
        let recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: recipientPublicKey)
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let ephemeralPub = ephemeral.publicKey.rawRepresentation
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: recipient)
        let sharedBytes = shared.withUnsafeBytes { Data($0) }

        // Clé symétrique NaCl : HSalsa20(shared, 16 zéros)
        let boxKey = hsalsa20(key: sharedBytes, input: Data(repeating: 0, count: 16))
        // Nonce NaCl SealedBox : Blake2b-24(ephemeralPub || recipientPub)
        var nonceInput = Data(capacity: 64)
        nonceInput.append(ephemeralPub)
        nonceInput.append(recipientPublicKey)
        let nonce = blake2b(nonceInput, outLen: 24)

        let boxed = secretbox(message: message, nonce: nonce, key: boxKey)
        var out = Data(capacity: 32 + boxed.count)
        out.append(ephemeralPub)
        out.append(boxed)
        return out
    }

    // MARK: - XSalsa20-Poly1305 (crypto_secretbox)

    private static func secretbox(message: Data, nonce: Data, key: Data) -> Data {
        let subkey = hsalsa20(key: key, input: nonce.prefix(16))
        let n8 = Data(nonce.suffix(8))
        var stream = Data(count: 32 + message.count)
        var counter: UInt64 = 0
        var offset = 0
        while offset < stream.count {
            let block = salsa20Block(key: subkey, nonce: n8, counter: counter)
            let take = min(64, stream.count - offset)
            stream.replaceSubrange(offset..<(offset + take), with: block.prefix(take))
            offset += take
            counter += 1
        }
        let polyKey = Data(stream.prefix(32))
        var cipher = Data(count: message.count)
        for i in 0..<message.count {
            cipher[i] = message[i] ^ stream[32 + i]
        }
        let tag = poly1305(message: cipher, key: polyKey)
        var out = Data(capacity: 16 + cipher.count)
        out.append(tag)
        out.append(cipher)
        return out
    }

    // MARK: - Salsa20 / HSalsa20

    private static func rotl32(_ v: UInt32, _ c: UInt32) -> UInt32 { (v << c) | (v >> (32 - c)) }

    private static func load32LE(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func store32LE(_ v: UInt32, into out: inout Data, _ offset: Int) {
        out[offset] = UInt8(v & 0xFF)
        out[offset + 1] = UInt8((v >> 8) & 0xFF)
        out[offset + 2] = UInt8((v >> 16) & 0xFF)
        out[offset + 3] = UInt8((v >> 24) & 0xFF)
    }

    private static func salsa20Core(_ x: inout [UInt32]) {
        for _ in 0..<10 {
            x[4] ^= rotl32(x[0] &+ x[12], 7); x[8] ^= rotl32(x[4] &+ x[0], 9)
            x[12] ^= rotl32(x[8] &+ x[4], 13); x[0] ^= rotl32(x[12] &+ x[8], 18)

            x[9] ^= rotl32(x[5] &+ x[1], 7); x[13] ^= rotl32(x[9] &+ x[5], 9)
            x[1] ^= rotl32(x[13] &+ x[9], 13); x[5] ^= rotl32(x[1] &+ x[13], 18)

            x[14] ^= rotl32(x[10] &+ x[6], 7); x[2] ^= rotl32(x[14] &+ x[10], 9)
            x[6] ^= rotl32(x[2] &+ x[14], 13); x[10] ^= rotl32(x[6] &+ x[2], 18)

            x[3] ^= rotl32(x[15] &+ x[11], 7); x[7] ^= rotl32(x[3] &+ x[15], 9)
            x[11] ^= rotl32(x[7] &+ x[3], 13); x[15] ^= rotl32(x[11] &+ x[7], 18)

            x[1] ^= rotl32(x[0] &+ x[3], 7); x[2] ^= rotl32(x[1] &+ x[0], 9)
            x[3] ^= rotl32(x[2] &+ x[1], 13); x[0] ^= rotl32(x[3] &+ x[2], 18)

            x[6] ^= rotl32(x[5] &+ x[4], 7); x[7] ^= rotl32(x[6] &+ x[5], 9)
            x[4] ^= rotl32(x[7] &+ x[6], 13); x[5] ^= rotl32(x[4] &+ x[7], 18)

            x[11] ^= rotl32(x[10] &+ x[9], 7); x[8] ^= rotl32(x[11] &+ x[10], 9)
            x[9] ^= rotl32(x[8] &+ x[11], 13); x[10] ^= rotl32(x[9] &+ x[8], 18)

            x[12] ^= rotl32(x[15] &+ x[14], 7); x[13] ^= rotl32(x[12] &+ x[15], 9)
            x[14] ^= rotl32(x[13] &+ x[12], 13); x[15] ^= rotl32(x[14] &+ x[13], 18)
        }
    }

    private static func hsalsa20(key: Data, input: Data) -> Data {
        var x: [UInt32] = [
            0x61707865, load32LE(key, 0), load32LE(key, 4), load32LE(key, 8),
            load32LE(key, 12), 0x3320646e, load32LE(input, 0), load32LE(input, 4),
            load32LE(input, 8), load32LE(input, 12), 0x79622d32, load32LE(key, 16),
            load32LE(key, 20), load32LE(key, 24), load32LE(key, 28), 0x6b206574,
        ]
        salsa20Core(&x)
        var out = Data(count: 32)
        let indices = [0, 5, 10, 15, 6, 7, 8, 9]
        for (i, idx) in indices.enumerated() { store32LE(x[idx], into: &out, i * 4) }
        return out
    }

    private static func salsa20Block(key: Data, nonce: Data, counter: UInt64) -> Data {
        let initial: [UInt32] = [
            0x61707865, load32LE(key, 0), load32LE(key, 4), load32LE(key, 8),
            load32LE(key, 12), 0x3320646e, load32LE(nonce, 0), load32LE(nonce, 4),
            UInt32(counter & 0xFFFF_FFFF), UInt32(counter >> 32), 0x79622d32, load32LE(key, 16),
            load32LE(key, 20), load32LE(key, 24), load32LE(key, 28), 0x6b206574,
        ]
        var x = initial
        salsa20Core(&x)
        var out = Data(count: 64)
        for i in 0..<16 { store32LE(x[i] &+ initial[i], into: &out, i * 4) }
        return out
    }

    // MARK: - Poly1305 (Donna 26-bit limbs)

    private static func poly1305(message: Data, key: Data) -> Data {
        let r0 = load32LE(key, 0) & 0x03FF_FFFF
        let r1 = (load32LE(key, 3) >> 2) & 0x03FF_FF03
        let r2 = (load32LE(key, 6) >> 4) & 0x03FF_C0FF
        let r3 = (load32LE(key, 9) >> 6) & 0x03F0_3FFF
        let r4 = (load32LE(key, 12) >> 8) & 0x000F_FFFF

        let s1 = r1 * 5, s2 = r2 * 5, s3 = r3 * 5, s4 = r4 * 5
        var h0: UInt32 = 0, h1: UInt32 = 0, h2: UInt32 = 0, h3: UInt32 = 0, h4: UInt32 = 0

        var offset = 0
        while offset < message.count {
            var block = Data(repeating: 0, count: 17)
            let take = min(16, message.count - offset)
            block.replaceSubrange(0..<take, with: message[offset..<(offset + take)])
            block[take] = 1
            let hibit: UInt32 = take == 16 ? (1 << 24) : 0

            h0 &+= load32LE(block, 0) & 0x03FF_FFFF
            h1 &+= (load32LE(block, 3) >> 2) & 0x03FF_FFFF
            h2 &+= (load32LE(block, 6) >> 4) & 0x03FF_FFFF
            h3 &+= (load32LE(block, 9) >> 6) & 0x03FF_FFFF
            h4 &+= (load32LE(block, 12) >> 8) | hibit

            let d0 = UInt64(h0) * UInt64(r0) + UInt64(h1) * UInt64(s4) + UInt64(h2) * UInt64(s3) + UInt64(h3) * UInt64(s2) + UInt64(h4) * UInt64(s1)
            var d1 = UInt64(h0) * UInt64(r1) + UInt64(h1) * UInt64(r0) + UInt64(h2) * UInt64(s4) + UInt64(h3) * UInt64(s3) + UInt64(h4) * UInt64(s2)
            var d2 = UInt64(h0) * UInt64(r2) + UInt64(h1) * UInt64(r1) + UInt64(h2) * UInt64(r0) + UInt64(h3) * UInt64(s4) + UInt64(h4) * UInt64(s3)
            var d3 = UInt64(h0) * UInt64(r3) + UInt64(h1) * UInt64(r2) + UInt64(h2) * UInt64(r1) + UInt64(h3) * UInt64(r0) + UInt64(h4) * UInt64(s4)
            var d4 = UInt64(h0) * UInt64(r4) + UInt64(h1) * UInt64(r3) + UInt64(h2) * UInt64(r2) + UInt64(h3) * UInt64(r1) + UInt64(h4) * UInt64(r0)

            var c = UInt32(d0 >> 26); h0 = UInt32(d0 & 0x03FF_FFFF)
            d1 += UInt64(c); c = UInt32(d1 >> 26); h1 = UInt32(d1 & 0x03FF_FFFF)
            d2 += UInt64(c); c = UInt32(d2 >> 26); h2 = UInt32(d2 & 0x03FF_FFFF)
            d3 += UInt64(c); c = UInt32(d3 >> 26); h3 = UInt32(d3 & 0x03FF_FFFF)
            d4 += UInt64(c); c = UInt32(d4 >> 26); h4 = UInt32(d4 & 0x03FF_FFFF)
            h0 &+= c * 5; c = h0 >> 26; h0 &= 0x03FF_FFFF; h1 &+= c

            offset += take
        }

        var c = h1 >> 26; h1 &= 0x03FF_FFFF; h2 &+= c
        c = h2 >> 26; h2 &= 0x03FF_FFFF; h3 &+= c
        c = h3 >> 26; h3 &= 0x03FF_FFFF; h4 &+= c
        c = h4 >> 26; h4 &= 0x03FF_FFFF; h0 &+= c * 5
        c = h0 >> 26; h0 &= 0x03FF_FFFF; h1 &+= c

        var g0 = h0 &+ 5; c = g0 >> 26; g0 &= 0x03FF_FFFF
        var g1 = h1 &+ c; c = g1 >> 26; g1 &= 0x03FF_FFFF
        var g2 = h2 &+ c; c = g2 >> 26; g2 &= 0x03FF_FFFF
        var g3 = h3 &+ c; c = g3 >> 26; g3 &= 0x03FF_FFFF
        let g4 = h4 &+ c &- (1 << 26)

        var mask = (g4 >> 31) &- 1
        g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask
        let g4m = g4 & mask
        mask = ~mask
        h0 = (h0 & mask) | g0; h1 = (h1 & mask) | g1; h2 = (h2 & mask) | g2; h3 = (h3 & mask) | g3; h4 = (h4 & mask) | g4m

        var f0 = ((h0) | (h1 << 26)) & 0xFFFF_FFFF
        var f1 = ((h1 >> 6) | (h2 << 20)) & 0xFFFF_FFFF
        var f2 = ((h2 >> 12) | (h3 << 14)) & 0xFFFF_FFFF
        var f3 = ((h3 >> 18) | (h4 << 8)) & 0xFFFF_FFFF

        var f = UInt64(f0) + UInt64(load32LE(key, 16)); f0 = UInt32(f & 0xFFFF_FFFF)
        f = UInt64(f1) + UInt64(load32LE(key, 20)) + (f >> 32); f1 = UInt32(f & 0xFFFF_FFFF)
        f = UInt64(f2) + UInt64(load32LE(key, 24)) + (f >> 32); f2 = UInt32(f & 0xFFFF_FFFF)
        f = UInt64(f3) + UInt64(load32LE(key, 28)) + (f >> 32); f3 = UInt32(f & 0xFFFF_FFFF)

        var tag = Data(count: 16)
        store32LE(f0, into: &tag, 0); store32LE(f1, into: &tag, 4)
        store32LE(f2, into: &tag, 8); store32LE(f3, into: &tag, 12)
        return tag
    }

    // MARK: - Blake2b (unkeyed, pour nonce 24 octets)

    private static let iv: [UInt64] = [
        0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
        0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179,
    ]
    private static let sigma: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
        [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
        [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
        [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
        [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
        [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
        [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
        [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
        [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0],
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
    ]

    private static func rotr64(_ v: UInt64, _ c: UInt64) -> UInt64 { (v >> c) | (v << (64 - c)) }

    private static func blake2b(_ data: Data, outLen: Int) -> Data {
        var h = iv
        h[0] ^= 0x0101_0000 ^ UInt64(outLen)
        var block = Data(repeating: 0, count: 128)
        let len = min(128, data.count)
        block.replaceSubrange(0..<len, with: data.prefix(len))

        var m = [UInt64](repeating: 0, count: 16)
        for i in 0..<16 {
            var v: UInt64 = 0
            for b in 0..<8 { v |= UInt64(block[i * 8 + b]) << (b * 8) }
            m[i] = v
        }

        var v = h + iv
        v[12] ^= UInt64(data.count)
        v[14] = ~v[14]

        func g(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ x: UInt64, _ y: UInt64) {
            v[a] = v[a] &+ v[b] &+ x; v[d] = rotr64(v[d] ^ v[a], 32)
            v[c] = v[c] &+ v[d]; v[b] = rotr64(v[b] ^ v[c], 24)
            v[a] = v[a] &+ v[b] &+ y; v[d] = rotr64(v[d] ^ v[a], 16)
            v[c] = v[c] &+ v[d]; v[b] = rotr64(v[b] ^ v[c], 63)
        }

        for r in 0..<12 {
            let s = sigma[r]
            g(0, 4, 8, 12, m[s[0]], m[s[1]]); g(1, 5, 9, 13, m[s[2]], m[s[3]])
            g(2, 6, 10, 14, m[s[4]], m[s[5]]); g(3, 7, 11, 15, m[s[6]], m[s[7]])
            g(0, 5, 10, 15, m[s[8]], m[s[9]]); g(1, 6, 11, 12, m[s[10]], m[s[11]])
            g(2, 7, 8, 13, m[s[12]], m[s[13]]); g(3, 4, 9, 14, m[s[14]], m[s[15]])
        }
        for i in 0..<8 { h[i] ^= v[i] ^ v[i + 8] }

        var out = Data(count: outLen)
        for i in 0..<outLen { out[i] = UInt8((h[i / 8] >> ((i % 8) * 8)) & 0xFF) }
        return out
    }
}
