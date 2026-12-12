import gleam/bit_array
import gleam/list
import gleam/string
import gleeunit
import lumina_messages

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn announce_me_round_trip_test() {
  let assert Ok(instance) =
    lumina_messages.string_to_instance_name("social.peoni.es")
  let assert Ok(alias) = lumina_messages.string_to_user_alias("mar")
  let message =
    lumina_messages.AnnounceMe(
      instance:,
      alias:,
      displayname: "Mar 🌷",
      creation: 1_795_216_191,
    )
  let assert Ok(bits) = lumina_messages.to_bits(message)
  assert lumina_messages.from_bits(bits) == Ok(message)
}

pub fn announce_me_display_name_byte_limit_test() {
  let assert Ok(instance) =
    lumina_messages.string_to_instance_name("social.peoni.es")
  let assert Ok(alias) = lumina_messages.string_to_user_alias("mar")

  // Each U+0301 takes two UTF-8 bytes but joins the preceding "a".
  let name = "a" <> string.repeat("\u{0301}", times: 32_499)
  let message = fn(displayname) {
    lumina_messages.AnnounceMe(instance:, alias:, displayname:, creation: 1)
  }

  let at_limit = name <> "b"
  assert string.byte_size(at_limit) == 65_000
  let assert Ok(bits) = lumina_messages.to_bits(message(at_limit))
  assert lumina_messages.from_bits(bits) == Ok(message(at_limit))

  let over_limit = at_limit <> "c"
  assert string.byte_size(over_limit) == 65_001
  assert string.length(over_limit) == 3
  assert lumina_messages.to_bits(message(over_limit))
    == Error(lumina_messages.DisplayNameTooLong)
}

fn fixture(size: Int) -> BitArray {
  list.repeat(<<0x5a>>, size) |> bit_array.concat
}

pub fn tagged_crypto_sizes_test() {
  let slh = lumina_messages.SlhDsaSha2256s
  let ed = lumina_messages.Ed25519
  assert lumina_messages.public_key(slh, fixture(32))
    == Error(lumina_messages.PubkeyWithWrongSize)
  assert lumina_messages.public_key(ed, <<fixture(32):bits, 1:1>>)
    == Error(lumina_messages.PubkeyWithWrongSize)
  assert lumina_messages.signature(slh, fixture(64))
    == Error(lumina_messages.SignatureWithWrongSize)
  assert lumina_messages.signature(ed, fixture(29_792))
    == Error(lumina_messages.SignatureWithWrongSize)
}

pub fn tagged_appoint_test() {
  let assert Ok(slh) =
    lumina_messages.public_key(lumina_messages.SlhDsaSha2256s, fixture(64))
  let assert Ok(ed) =
    lumina_messages.public_key(lumina_messages.Ed25519, fixture(32))
  list.each([#(slh, 0), #(ed, 1)], fn(pair) {
    let #(key, tag) = pair
    let value =
      lumina_messages.Appoint(key, lumina_messages.Delegate, 40_000, 12)
    let assert Ok(bits) = lumina_messages.to_bits(value)
    let assert <<0, 1, actual:8, _:bits>> = bits
    assert actual == tag
    assert lumina_messages.from_bits(bits) == Ok(value)
  })
}

pub fn envelope_round_trip_test() {
  let assert Ok(actor) =
    lumina_messages.public_key(lumina_messages.SlhDsaSha2256s, fixture(64))
  let assert Ok(root_signature) =
    lumina_messages.signature(lumina_messages.SlhDsaSha2256s, fixture(29_792))
  let assert Ok(ed_signature) =
    lumina_messages.signature(lumina_messages.Ed25519, fixture(64))
  let root =
    lumina_messages.PoliteMessageSignedBits(
      actor,
      lumina_messages.MainSigner,
      <<0, 2>>,
      root_signature,
    )
  let assert Ok(hash) = lumina_messages.appointment_hash(fixture(32))
  let other =
    lumina_messages.PoliteMessageSignedBits(
      actor,
      lumina_messages.DelegateSigner(hash),
      <<0, 3, 42>>,
      ed_signature,
    )
  list.each([[root], [root, other]], fn(entries) {
    let assert Ok([bits]) = lumina_messages.package(entries)
    let assert <<0, 0, 0x4c, 0x4d, 0x4e, 0x41, count:16, _:bits>> = bits
    assert count == list.length(entries)
    assert lumina_messages.unpackage(bits) == Ok(entries)
    assert lumina_messages.unpackage(<<bits:bits, 0>>)
      == Error(lumina_messages.MalformedPackage)
  })
}

pub fn envelope_malformed_test() {
  let header = <<0, 0, 0x4c, 0x4d, 0x4e, 0x41, 0, 1>>
  let key = fixture(32)
  assert lumina_messages.unpackage(<<1:16>>)
    == Error(lumina_messages.MalformedPackage)
  assert lumina_messages.unpackage(<<0, 0, 0x4c, 0x4d, 0x4e, 0x41, 2>>)
    == Error(lumina_messages.MalformedPackage)
  assert lumina_messages.unpackage(<<header:bits, 1:32, 0xff>>)
    == Error(lumina_messages.UnknownKeyAlgorithm(255))
  assert lumina_messages.unpackage(<<header:bits, 34:32, 1, key:bits, 0xff>>)
    == Error(lumina_messages.UnknownSignerTag(255))
  assert lumina_messages.unpackage(<<header:bits, 34:32, 1, key:bits, 1>>)
    == Error(lumina_messages.MalformedPackage)
  assert lumina_messages.unpackage(<<header:bits, 35:32, 1, key:bits, 0, 0xff>>)
    == Error(lumina_messages.UnknownKeyAlgorithm(255))
  assert lumina_messages.unpackage(<<header:bits, 35:32, 1, key:bits, 0, 0>>)
    == Error(lumina_messages.MalformedPackage)
  assert lumina_messages.unpackage(<<header:bits, 36:32, 1, key:bits, 0, 0>>)
    == Error(lumina_messages.MalformedPackage)
  assert lumina_messages.unpackage(<<
      0,
      0,
      0x4c,
      0x4d,
      0x4e,
      0x41,
      65_535:16,
    >>)
    == Error(lumina_messages.MalformedPackage)
  assert lumina_messages.package([]) == Ok([])
}

pub fn signing_input_binds_signer_and_actor_test() {
  let key = fixture(32)
  let assert Ok(actor) =
    lumina_messages.public_key(lumina_messages.Ed25519, key)
  let assert Ok(hash) = lumina_messages.appointment_hash(fixture(32))
  let assert Ok(other_hash) =
    lumina_messages.appointment_hash(<<0, fixture(31):bits>>)
  let msg = <<0, 3, 42>>
  let signer = lumina_messages.DelegateSigner(hash)
  let assert Ok(signing) = lumina_messages.signing_input(actor, signer, msg)
  assert signing
    == <<
      "Lumina/Polite/SignedMessage":utf8,
      0,
      1,
      key:bits,
      1,
      fixture(32):bits,
      msg:bits,
    >>
  assert lumina_messages.signing_input(
      actor,
      lumina_messages.DelegateSigner(other_hash),
      msg,
    )
    != Ok(signing)
  assert lumina_messages.signing_input(actor, lumina_messages.MainSigner, msg)
    != Ok(signing)
}

pub fn envelope_size_boundary_test() {
  let assert Ok(key) =
    lumina_messages.public_key(lumina_messages.Ed25519, fixture(32))
  let assert Ok(signed) =
    lumina_messages.signature(lumina_messages.Ed25519, fixture(64))
  let entry = fn(message) {
    lumina_messages.PoliteMessageSignedBits(
      key,
      lumina_messages.MainSigner,
      message,
      signed,
    )
  }
  let payload = bit_array.from_string(string.repeat("z", 1_048_576 - 112))
  let assert Ok([bits]) = lumina_messages.package([entry(payload)])
  assert bit_array.byte_size(bits) == 1_048_575
  assert lumina_messages.unpackage(bits) == Ok([entry(payload)])
  assert lumina_messages.package([entry(<<payload:bits, 0>>)])
    == Error(lumina_messages.PackageTooLarge)
  assert lumina_messages.unpackage(<<bits:bits, 0>>)
    == Error(lumina_messages.PackageTooLarge)
  let next = entry(<<0, 2>>)
  // Framed overhead is 103 bytes per Ed25519 entry, plus the 8-byte package header.
  let first = fn(adjustment) {
    entry(
      bit_array.from_string(string.repeat(
        "z",
        1_048_576 - 8 - 206 - 2 + adjustment,
      )),
    )
  }
  let assert Ok([just_under]) = lumina_messages.package([first(-1), next])
  assert bit_array.byte_size(just_under) == 1_048_575
  list.each([0, 1], fn(adjustment) {
    let original = [first(adjustment), next]
    let assert Ok([a, b]) = lumina_messages.package(original)
    let assert Ok([first_decoded]) = lumina_messages.unpackage(a)
    let assert Ok([second_decoded]) = lumina_messages.unpackage(b)
    assert [first_decoded, second_decoded] == original
  })
}

pub fn maximum_announce_me_splits_test() {
  let label = string.repeat("a", 63)
  let domain =
    label
    <> "."
    <> label
    <> "."
    <> label
    <> "."
    <> string.repeat("b", 59)
    <> ".a"
  let assert Ok(instance) = lumina_messages.string_to_instance_name(domain)
  let assert Ok(alias) =
    lumina_messages.string_to_user_alias(string.repeat("a", 25))
  // One base per grapheme, plus combining marks (2 bytes each).
  let displayname =
    "a" <> string.repeat("\u{0301}", 32_300) <> string.repeat("b", 399)
  assert string.length(displayname) == 400
  assert string.byte_size(displayname) == 65_000
  let assert Ok(actor) =
    lumina_messages.public_key(lumina_messages.SlhDsaSha2256s, fixture(64))
  let assert Ok(hash) = lumina_messages.appointment_hash(fixture(32))
  let assert Ok(signed) =
    lumina_messages.signature(lumina_messages.SlhDsaSha2256s, fixture(29_792))
  let expected =
    [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
    |> list.map(fn(creation) {
      let value =
        lumina_messages.AnnounceMe(instance:, alias:, displayname:, creation:)
      let assert Ok(payload) = lumina_messages.to_bits(value)
      assert bit_array.byte_size(payload) == 65_294
      assert lumina_messages.from_bits(payload) == Ok(value)
      lumina_messages.PoliteMessageSignedBits(
        actor,
        lumina_messages.DelegateSigner(hash),
        payload,
        signed,
      )
    })
  let assert Ok([first, second]) = lumina_messages.package(expected)
  assert bit_array.byte_size(first) == 1_047_087
  assert bit_array.byte_size(second) == 95_197
  let assert Ok(first) = lumina_messages.unpackage(first)
  let assert Ok(second) = lumina_messages.unpackage(second)
  assert list.length(first) == 11
  assert list.append(first, second) == expected
}
