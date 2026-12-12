import gleeunit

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
}
