//// **Lumina > Protocol >**
//// # DID decoding and encoding
////
//// Holds tools and definition de/en-coding `did:`'s into and from public keys.

import gleam/bit_array
import gleam/list
import gleam/result
import gleam/string

const did_key_prefix_ed25519 = <<0xed01:16>>

const did_key_prefix_slh_dsa_sha2_256s = <<0xa824:16>>

/// Encodes a public key into a `did:lumina: ...` DID, allowing it to be a unique identifyer over the larger federated
/// Lumina network.
///
/// When encoding, the key length is used to differentiate `ed25519` from `slhdsa-sha2-256s`, if not kept in mind this
/// may break future key types.
pub fn pk_ldid_encode(pubkey pk: BitArray) -> String {
  let payload = bit_array.base64_url_encode(pk, False)
  case bit_array.bit_size(pk) {
    256 -> "did:lumina:" <> payload
    512 -> "did:lumina:slhdsa-sha2-256s:" <> payload
    _ -> panic as "Unsupported Lumina public key length"
  }
}

/// Encodes a public key into a `did:key: ...` DID, allowing it to be a unique identifyer over the larger federated
/// Lumina network.
///
/// When encoding, the key length is used to differentiate `ed25519` from `slhdsa-sha2-256s`, if not kept in mind this
/// may break future key types.
///
/// > The `slhdsa-sha2-256s` multibase codec is still considered a draft, if it ever changes, Lumina is expected to decode
/// > the two versions equally.
pub fn pk_ldid_key_encode(pubkey pk: BitArray) -> String {
  let prefix = case bit_array.bit_size(pk) {
    256 -> did_key_prefix_ed25519
    512 -> did_key_prefix_slh_dsa_sha2_256s
    _ -> panic as "Unsupported Lumina public key length"
  }
  "did:key:z" <> base58_encode(bit_array.concat([prefix, pk]))
}

pub type DidDecodeError {
  DidUnsupported
  DidInvalidBase64
  DidKeyInvalidBase58
  DidKeyUnknownPrefix
  DidInvalidKeyLength
}

fn check_key_length(
  key: BitArray,
  expected_bits: Int,
) -> Result(BitArray, DidDecodeError) {
  case bit_array.bit_size(key) == expected_bits {
    True -> Ok(key)
    False -> Error(DidInvalidKeyLength)
  }
}

/// Decode the public key bytes for local identity lookup, not signature dispatch.
/// Legacy untagged did:lumina values are Ed25519 only.
pub fn pk_ldid_decode(
  lumina_did ldid: String,
) -> Result(BitArray, DidDecodeError) {
  case ldid {
    "did:lumina:slhdsa-sha2-256s:" <> payload -> {
      use key <- result.try(
        bit_array.base64_url_decode(payload)
        |> result.replace_error(DidInvalidBase64),
      )
      check_key_length(key, 512)
    }
    "did:lumina:" <> payload -> {
      use key <- result.try(
        bit_array.base64_url_decode(payload)
        |> result.replace_error(DidInvalidBase64),
      )
      check_key_length(key, 256)
    }
    "did:key:z" <> payload -> {
      use bits <- result.try(
        result.try_recover(
          result.replace_error(base58_decode(payload), DidKeyInvalidBase58),
          fn(original_error) {
            bit_array.base64_url_decode(payload)
            |> result.replace_error(original_error)
          },
        ),
      )
      case bits {
        <<prefix:size(16), key:bits>>
          if <<prefix:16>> == did_key_prefix_ed25519
        -> check_key_length(key, 256)
        <<prefix:size(16), key:bits>>
          if <<prefix:16>> == did_key_prefix_slh_dsa_sha2_256s
        -> check_key_length(key, 512)
        _ -> Error(DidKeyUnknownPrefix)
      }
    }
    "did:key:" <> _ -> Error(DidKeyUnknownPrefix)
    _ -> Error(DidUnsupported)
  }
}

// Bitcoin-alphabet Base58 implementation ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

const base58_btc_alphabet =
  "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"

/// Encode bytes, preserving one `1` per leading zero byte.
pub fn base58_encode(bytes: BitArray) -> String {
  let assert 0 = bit_array.bit_size(bytes) % 8 as "Base58 requires whole bytes"
  let #(zeros, digits) = base58_encode_bytes(bytes, 0, [])
  let chars = string.to_graphemes(base58_btc_alphabet)
  string.repeat("1", zeros)
  <> string.concat(
    list.reverse(
      list.map(digits, fn(digit) {
        let assert Ok(char) = list.first(list.drop(chars, digit))
        char
      }),
    ),
  )
}

fn base58_encode_bytes(
  bytes: BitArray,
  zeros: Int,
  digits: List(Int),
) -> #(Int, List(Int)) {
  case bytes, digits {
    <<0, rest:bits>>, [] -> base58_encode_bytes(rest, zeros + 1, [])
    <<byte, rest:bits>>, _ ->
      base58_encode_bytes(
        rest,
        zeros,
        base58_accumulate(digits, 256, 58, byte, []),
      )
    _, _ -> #(zeros, digits)
  }
}

/// Decode only the Bitcoin alphabet, preserving leading zero bytes.
pub fn base58_decode(encoded: String) -> Result(BitArray, Nil) {
  base58_decode_chars(
    string.to_graphemes(encoded),
    string.to_graphemes(base58_btc_alphabet),
    0,
    [],
  )
}

fn base58_decode_chars(
  chars: List(String),
  alphabet: List(String),
  zeros: Int,
  bytes: List(Int),
) -> Result(BitArray, Nil) {
  case chars, bytes {
    ["1", ..rest], [] -> base58_decode_chars(rest, alphabet, zeros + 1, [])
    [char, ..rest], _ -> {
      use digit <- result.try(base58_digit_index(alphabet, char, 0))
      base58_decode_chars(
        rest,
        alphabet,
        zeros,
        base58_accumulate(bytes, 58, 256, digit, []),
      )
    }
    [], _ ->
      list.fold(bytes, [], fn(acc, byte) { [<<byte>>, ..acc] })
      |> list.append(list.repeat(<<0>>, zeros), _)
      |> bit_array.concat
      |> Ok
  }
}

fn base58_digit_index(
  chars: List(String),
  wanted: String,
  index: Int,
) -> Result(Int, Nil) {
  case chars {
    [] -> Error(Nil)
    [char, ..] if char == wanted -> Ok(index)
    [_, ..rest] -> base58_digit_index(rest, wanted, index + 1)
  }
}

// Digits are least-significant first. Keep each intermediate value below
// 58 * 256 rather than relying on integers wider than JavaScript can represent.
fn base58_accumulate(
  digits: List(Int),
  multiplier: Int,
  radix: Int,
  carry: Int,
  acc: List(Int),
) -> List(Int) {
  case digits, carry {
    [], 0 -> list.reverse(acc)
    [], _ ->
      base58_accumulate([], multiplier, radix, carry / radix, [
        carry % radix,
        ..acc
      ])
    [digit, ..rest], _ -> {
      let value = digit * multiplier + carry
      base58_accumulate(rest, multiplier, radix, value / radix, [
        value % radix,
        ..acc
      ])
    }
  }
}
