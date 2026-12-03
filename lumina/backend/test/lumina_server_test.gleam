import gleam/bit_array
import gleam/string
import gleeunit
import lumina_messages/did

// Imported to test
import lumina_server/async_crypto

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn async_crypto_1_test() {
  let keys = async_crypto.generate_keypair()

  let signature =
    async_crypto.sign(
      message: <<"Hello, Joe!":utf8>>,
      private_key: keys.private_key,
    )
  // Correct contents
  assert async_crypto.verify(
    message: <<"Hello, Joe!":utf8>>,
    signature:,
    pub_key: keys.public_key,
  )
  // Forged contents
  assert !async_crypto.verify(
    message: <<"Bye, Joe?":utf8>>,
    signature:,
    pub_key: keys.public_key,
  )
}

/// Parses the did found in https://w3c-ccg.github.io/did-key-spec/#example-a-simple-ed25519-did-key-value
/// and matches it against what in my belief should be the original public key.
pub fn did_key_ref_decode_test() {
  let ref = "did:key:z6MkhaXgBZDvotDkL5257faiztiGiC2QtKLGpbnnEGta2doK"
  assert did.pk_ldid_decode(ref)
    == Ok(<<
      46,
      111,
      204,
      227,
      103,
      1,
      220,
      121,
      20,
      136,
      224,
      208,
      177,
      116,
      92,
      193,
      227,
      58,
      76,
      28,
      159,
      204,
      65,
      198,
      59,
      211,
      67,
      219,
      190,
      9,
      112,
      230,
    >>)
}

pub fn did_key_did_lumina_match_test() {
  let pubkey = async_crypto.generate_keypair().public_key

  let keydid = did.pk_ldid_key_encode(pubkey)

  let lumdid = did.pk_ldid_encode(pubkey)
  let assert #(Ok(decoded_lum), Ok(decoded_key)) = #(
    did.pk_ldid_decode(lumdid),
    did.pk_ldid_decode(keydid),
  )
  assert decoded_lum == decoded_key
}

pub fn slh_dsa_identity_test() {
  let keys = async_crypto.generate_identity_keypair()
  let message = <<"identity test":utf8>>
  let signature = async_crypto.sign_slh_dsa_sha2_256s(message, keys.private_key)
  assert async_crypto.verify_slh_dsa_sha2_256s(
    message,
    signature,
    keys.public_key,
  )
  assert !async_crypto.verify_slh_dsa_sha2_256s(
    <<"changed":utf8>>,
    signature,
    keys.public_key,
  )
  assert !async_crypto.verify_slh_dsa_sha2_256s(message, <<>>, keys.public_key)
  let did = did.pk_ldid_encode(keys.public_key)
  assert string.starts_with(did, "did:lumina:slhdsa-sha2-256s:")
  assert did.pk_ldid_decode(did) == Ok(keys.public_key)
  assert did.pk_ldid_decode(did.pk_ldid_key_encode(keys.public_key))
    == Ok(keys.public_key)
  let legacy = async_crypto.generate_keypair()
  assert did.pk_ldid_decode(
      "did:lumina:slhdsa-sha2-256s:"
      <> bit_array.base64_url_encode(legacy.public_key, False),
    )
    == Error(did.DidInvalidKeyLength)
}

pub fn slh_dsa_did_key_wire_format_test() {
  // Byte fixture for codec tests only; no signing key is associated with it.
  let public_key = <<
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    31,
    32,
    33,
    34,
    35,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    43,
    44,
    45,
    46,
    47,
    48,
    49,
    50,
    51,
    52,
    53,
    54,
    55,
    56,
    57,
    58,
    59,
    60,
    61,
    62,
    63,
  >>
  let expected =
    "did:key:z28VTP8wYgh2wHyNZ5y5TVEXBMNpDZGoCnxHA5npdRfTLCkcMShUHCtZXvAs2MX425GsFhw37dnTpcaKikBDCZU6qK7k"
  assert did.pk_ldid_key_encode(public_key) == expected
  assert did.pk_ldid_decode(expected) == Ok(public_key)
}
