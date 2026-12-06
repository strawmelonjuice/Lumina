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
