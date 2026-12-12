//// **Lumina > Protocol >**
//// # Message en/decoding and packaging
////
//// Holds tools and definition for Lumina's `Polite Protocol` messages and its binary format.

// Lumina/Peonies
// Copyright (C) 2018-2026 MLC 'Strawmelonjuice' Bloeiman and contributors.
//
// This software is licensed under the European Union Public Licence (EUPL) v1.2.
// You may not use this work except in compliance with the Licence.
// You may obtain a copy of the Licence at: https://joinup.ec.europa.eu/collection/eupl/eupl-text-eupl-12
//
// AI TRAINING NOTICE: Rights for TDM and AI training are EXPRESSLY RESERVED
// under Art 4(3) Dir 2019/790. AI training constitutes a Derivative Work.
// See LICENCE file in the repository root for full details.
//
//
// This software is provided "AS IS", WITHOUT WARRANTY OF ANY KIND.
// See the Licence for the specific language governing permissions and limitations.

// Imports ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
import gleam/bit_array
import gleam/list
import gleam/pair
import gleam/result
import gleam/string

// Message carrier types ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
/// A signed messages' bits, the message within is decodable, but it's signature must still be verified before executing
/// it.
pub type PoliteMessageSignedBits {
  PoliteMessageSignedBits(
    actor: PublicKey,
    signer: Signer,
    message: BitArray,
    signature: Signature,
  )
}

/// The signing key is either the actor's main key or the one in an appointment.
/// A reference does not itself authorize the signer.
pub type Signer {
  MainSigner
  DelegateSigner(AppointmentHash)
}

/// After verifying and decoding [`PoliteMessageSignedBits`](#PoliteMessageSignedBits), you can construct it into this.
pub type PoliteMessageVerified {
  PoliteMessageVerified(
    actor: BitArray,
    message: PoliteMessage,
    source: #(BitArray, BitArray),
  )
}

/// Messages send by certain `actors`, which in this case are always the owner of a `did:lumina:`.
/// They can be [`to_bits()`](#to_bits)'ed into a BitArray, then signed into a [`SignedMessage`](#SignedMessage)
/// and then packaged for sending or serving.
///
/// Normally a message signed with a delegated key is packaged with it's `Appoint`, so that a receiving
/// instance immediately knows this message was authored.
/// A _privileged message_ is a message only to be signed with the master key.
///
/// Most message types are user messages, but infrastructural messages also exist. An _infrastructural message_ has an
/// instance as it's actor. The instance signs these message with it's own keypair, of which the public key is available
/// on `/_lumina/lookup/instance/key`. To accomodate this, all infrastructural messages carry their origin as first field.
pub type PoliteMessage {
  /// Grants a certain key a certain scope of rights.
  ///
  /// _This is a privileged user message._
  Appoint(
    pubkey: PublicKey,
    scope: SubkeyScope,
    expires_after: Int,
    creation: Int,
  )

  /// A request for immediate invalidation of all data surrounding
  /// this actor and it's other messages. This permanently (unless
  /// successfully defederated) 'deletes' an account, it's did should
  /// never be used again.
  ///
  /// _This is a privileged user message._
  Dissolve

  /// Announces the actor, this places them on an instance, makes them
  /// easier to lookup, and visible over gossip. This is also served from
  /// the `/_lumina/lookup/user/who/<did>` endpoint, along with all the `Appoint`s
  ///
  /// New AnnounceMe messages are made when for example a user changes their instance, or set a new displayname.
  ///
  /// _This is a user message_
  AnnounceMe(
    /// Instance name (domain name) this actor lives on.
    instance: InstanceName,
    /// Username for this actor.
    alias: UserAlias,
    /// Displayname for this actor, limited to 400 grapheme clusters.
    displayname: String,
    /// Moment of creation of this AnnounceMe message, not when this actor was created.
    creation: Int,
  )

  /// A looking message is added to the instance portfolio when the instance is missing a resource.
  ///
  /// _This is an infrastructural message_
  Looking(origin: InstanceName, subtype: Looking)
  /// A got message can be posted into `/_lumina/posted/messages` and posted onto the gossip portfolio.
  /// If the requested resource is a message, the message will be posted directly, and no Got message needs be created.
  ///
  /// _This is an infrastructural message_
  Got(origin: InstanceName, for: Looking)
}

pub type KeyAlgorithm {
  SlhDsaSha2256s
  Ed25519
}

/// A looking message is added to the instance portfolio when the instance is missing a resource.
/// Any instance getting a Looking message has two options:
/// - They don't have the resource, and instead forward the message into their gossip portfolio, adding their own as well.
/// - They have it! And send either a `Got` message back to the origin (or in case of in-band requested resources, post
/// 	 the message itself) and onto their gossip portfolio.
pub type Looking {
  /// `LookingMedia` specifically searches for a media file, media files are never send over the wire, that wouldn't be
  /// polite. Instead they are content-addressed by a SHA-256 hash. The got message for this message
  LookingMedia(media: BitArray, mime: String)
}

/// Scopes to which a subkey can have access.
pub type SubkeyScope {
  /// Most common usage, this is a subkey meant for signing messages on the actor's behalf.
  Delegate
  /// This public key belongs to an actor, and that
  /// actor and all it's delegate keys are now allowed to write any unprivileged message on the managed actor's behalf.
  /// This may be used for bots or organisational accounts.
  Managed
}

/// Returned when an error occurrs within one of Lumina's polite message helpers
pub type Error {
  /// The message being decoded does not have the expected shape.
  UnrecognisedMessage(tag: Int)
  /// The [`Appoint`](#PoliteMessage) scope defined does not exist.
  ScopeDoesNotExist(numbered: Int)
  /// Tried decoding or packaging an invalid message.
  InvalidMessage
  /// Tried packaging or encoding a public key of a size different than its algorithm requires.
  PubkeyWithWrongSize
  UnknownKeyAlgorithm(Int)
  InvalidAppointmentHashSize
  UnknownSignerTag(Int)
  PackageTooLarge
  /// The message signature being packaged is of a size different than its algorithm requires.
  SignatureWithWrongSize
  /// While unzipping a badge of messages, got another number of packages than advertised.
  WrongNumberOfMessages(expected: Int, got: Int)
  /// While unzipping a bage of messages, the bytes did not line up correctly to shape an array of messages.
  UnalignedBadge
  /// Tried unpacking a package or badge of packages that did not meet expected shape.
  MalformedPackage
  /// An instance name must be a valid domain name, constructing an instance name from a string may fail if this string
  /// exceeds 254 grapheme clusters.
  InstanceNameTooLong
  /// Instance name may not be empty.
  InstanceNameEmpty
  /// Instance name must have a valid domain name format.
  InvalidDomainFormat
  /// Instance name must have valid domain name label length
  InvalidLabelLength
  /// Input contained invalid characters.
  InvalidCharacters
  /// User alias (username) is 25 characters or longer.
  UserAliasTooLong
  UserAliasContainsInvalidCharacters
  DisplayNameTooLong
}

// Constants ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

/// A signed package may not exceed 1 MiB, or 1048576 bytes.
const max_package_bytes = 1_048_576

/// The package header, which consists out of the package format `0LMNA` and the number of messages bundled into the package.
const package_header_bytes = 8

// Functions ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

/// Canonical signature input, independent of batch position or other entries.
/// Callers must resolve and authorize the signer, and verify using that key's algorithm.
pub fn signing_input(
  actor: PublicKey,
  signer: Signer,
  message: BitArray,
) -> Result(BitArray, Error) {
  case bit_array.bit_size(message) % 8 {
    0 -> {
      let actor_bits = encode_key(actor)
      let signer_bits = encode_signer(signer)
      Ok(<<
        "Lumina/Polite/SignedMessage":utf8,
        0,
        actor_bits:bits,
        signer_bits:bits,
        message:bits,
      >>)
    }
    _ -> Error(InvalidMessage)
  }
}

/// Bytes to hash with SHA-256 for an appointment reference: one signed entry,
/// prefixed by its hash domain, independent of the surrounding batch.
/// The caller still needs to establish that this is an authorized main-signed Appoint.
pub fn appointment_hash_input(
  value: PoliteMessageSignedBits,
) -> Result(BitArray, Error) {
  case value.signer, from_bits(value.message) {
    MainSigner, Ok(Appoint(..)) -> {
      let entry = encode_entry(value)
      Ok(<<"Lumina/Polite/Appointment":utf8, 0, entry:bits>>)
    }
    _, _ -> Error(InvalidMessage)
  }
}

/// Encode entries in order into packages strictly smaller than 1 MiB.
/// Empty input yields no packages. An entry that cannot fit alone is an error.
pub fn package(
  from_message from: List(PoliteMessageSignedBits),
) -> Result(List(BitArray), Error) {
  let finish_package = fn(entries: List(BitArray), count: Int) -> BitArray {
    bit_array.concat([
      <<0, 0, 0x4c, 0x4d, 0x4e, 0x41, count:16>>,
      ..list.reverse(entries)
    ])
  }
  use #(packages, entries, count, _) <- result.map(
    list.try_fold(from, #([], [], 0, package_header_bytes), fn(state, value) {
      let #(packages, entries, count, total) = state
      let signer_size = case value.signer {
        MainSigner -> 1
        DelegateSigner(_) -> 33
      }
      let size =
        2
        + key_size(value.actor.algorithm)
        + signer_size
        + signature_size(value.signature.algorithm)
        + bit_array.byte_size(value.message)
      let framed_size = 4 + size
      case
        bit_array.bit_size(value.message) % 8,
        package_header_bytes + framed_size < max_package_bytes
      {
        _, False -> Error(PackageTooLarge)
        0, True -> {
          let entry = encode_entry(value)
          let framed = <<size:32, entry:bits>>
          case total + framed_size < max_package_bytes {
            True ->
              Ok(#(
                packages,
                [framed, ..entries],
                count + 1,
                total + framed_size,
              ))
            False ->
              Ok(#(
                [finish_package(entries, count), ..packages],
                [framed],
                1,
                package_header_bytes + framed_size,
              ))
          }
        }
        _, _ -> Error(MalformedPackage)
      }
    }),
  )
  case entries {
    [] -> list.reverse(packages)
    _ -> list.reverse([finish_package(entries, count), ..packages])
  }
}

pub fn unpackage(
  payload payload: BitArray,
) -> Result(List(PoliteMessageSignedBits), Error) {
  case bit_array.byte_size(payload) >= max_package_bytes {
    True -> Error(PackageTooLarge)
    False ->
      case payload {
        <<0, 0, 0x4c, 0x4d, 0x4e, 0x41, count:16, rest:bits>> if count > 0 ->
          unpack_entries(rest, count, [])
        _ -> Error(MalformedPackage)
      }
  }
}

fn unpack_entries(
  input: BitArray,
  count: Int,
  acc: List(PoliteMessageSignedBits),
) -> Result(List(PoliteMessageSignedBits), Error) {
  case count, input {
    0, <<>> -> Ok(list.reverse(acc))
    n, <<size:32, entry:bytes-size(size), rest:bits>> if n > 0 -> {
      use #(actor, tail) <- result.try(take_key(entry))
      use #(signer, tail) <- result.try(take_signer(tail))
      use #(signature, message) <- result.try(fn(input: BitArray) -> Result(
        #(Signature, BitArray),
        Error,
      ) {
        case input {
          <<tag:8, tail:bits>> -> {
            use algorithm <- result.try(fn(tag: Int) -> Result(
              KeyAlgorithm,
              Error,
            ) {
              case tag {
                0 -> Ok(SlhDsaSha2256s)
                1 -> Ok(Ed25519)
                _ -> Error(UnknownKeyAlgorithm(tag))
              }
            }(tag))
            let size = signature_size(algorithm)
            case tail {
              <<bits:bytes-size(size), rest:bits>> -> {
                use signed <- result.map(signature(algorithm, bits))
                #(signed, rest)
              }
              _ -> Error(MalformedPackage)
            }
          }
          _ -> Error(MalformedPackage)
        }
      }(tail))
      unpack_entries(rest, count - 1, [
        PoliteMessageSignedBits(actor:, signer:, message:, signature:),
        ..acc
      ])
    }
    _, _ -> Error(MalformedPackage)
  }
}

/// Takes a message in `BitArray` form coming from [`to_bits`](#to_bits) or from [`unpackage`](#unpackage) and turns it
/// into a [`PoliteMessage`](#PoliteMessage) type.
pub fn from_bits(payload: BitArray) -> Result(PoliteMessage, Error) {
  case payload {
    <<0x00, 0x01, rest:bits>> -> {
      use #(pubkey, fields) <- result.try(take_key(rest))
      case fields {
        <<scope_int:8, expires_after:64, creation:64>> -> {
          use target <- result.map(case scope_int {
            1 -> Ok(Delegate)
            2 -> Ok(Managed)
            numbered -> Error(ScopeDoesNotExist(numbered:))
          })
          Appoint(pubkey:, scope: target, expires_after:, creation:)
        }
        _ -> Error(InvalidMessage)
      }
    }
    <<0x00, 0x02>> -> Ok(Dissolve)

    <<
      0x00,
      0x03,
      instance_len:16,
      instance:bytes-size(instance_len),
      alias_len:16,
      alias:bytes-size(alias_len),
      displayname_len:16,
      displayname:bytes-size(displayname_len),
      creation:64,
    >> -> {
      {
        use instance <- result.try(
          bit_array.to_string(instance)
          |> result.replace_error(InvalidMessage)
          |> result.try(string_to_instance_name),
        )
        use alias <- result.try(
          bit_array.to_string(alias)
          |> result.replace_error(InvalidMessage)
          |> result.try(string_to_user_alias),
        )
        use _ <- result.try(case displayname_len <= 65_000 {
          True -> Ok(Nil)
          False -> Error(DisplayNameTooLong)
        })
        use displayname <- result.try(
          bit_array.to_string(displayname)
          |> result.replace_error(InvalidMessage),
        )
        use _ <- result.try(case string.length(displayname) <= 400 {
          True -> Ok(Nil)
          False -> Error(DisplayNameTooLong)
        })

        Ok(AnnounceMe(instance:, alias:, displayname:, creation:))
      }
    }

    <<tag:16, _rest:bits>> -> {
      Error(UnrecognisedMessage(tag:))
    }

    _ -> Error(InvalidMessage)
  }
}

/// Turns a [`PoliteMessage`](#PoliteMessage) into a `BitArray`, suitable for signing, then contructing it into
/// an [`PoliteMessageSignedBits`](#PoliteMessageSignedBits) which can be packaged and sent or served.
pub fn to_bits(message message: PoliteMessage) -> Result(BitArray, Error) {
  case message {
    Appoint(pubkey:, scope:, expires_after:, creation:) -> {
      let key = encode_key(pubkey)
      let scope_tag = case scope {
        Delegate -> 1
        Managed -> 2
      }
      Ok(<<0x00, 0x01, key:bits, scope_tag:8, expires_after:64, creation:64>>)
    }
    Dissolve -> Ok(<<0x00, 0x02>>)
    AnnounceMe(instance:, alias:, displayname:, creation:) -> {
      let displayname_bits = <<displayname:utf8>>
      case
        string.length(displayname) <= 400
        && bit_array.byte_size(displayname_bits) <= 65_000
      {
        True -> {
          let instance = <<instance.name:utf8>>
          let alias = <<alias.username:utf8>>
          let displayname = displayname_bits
          <<
            0x00,
            0x03,
            bit_array.byte_size(instance):16,
            instance:bits,
            bit_array.byte_size(alias):16,
            alias:bits,
            bit_array.byte_size(displayname):16,
            displayname:bits,
            creation:64,
          >>
          |> Ok
        }
        False -> Error(DisplayNameTooLong)
      }
    }
    Looking(..) | Got(..) ->
      todo as "Not yet implemented: infrastructural message encoding/decoding."
  }
}

// Helper functions ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

/// Checks to see if message is privileged, and so, should be verified before other messages, and also can only be
/// verified with the actor's main signature.
pub fn is_privileged(message msg: PoliteMessage) -> Bool {
  case msg {
    Appoint(..) | Dissolve -> True
    // We do not use a _ here, we want to be explicit.
    AnnounceMe(..) | Looking(..) | Got(..) -> False
  }
}

/// Checks to see if message in these bytes is privileged, and so, should be verified before other messages, and also can only be
/// verified with the actor's main signature.
///
/// Leaves the non-privileged messages in the second half of the tuple.
pub fn filter_privileged_bits(
  message_bits payload: List(BitArray),
) -> Result(#(List(PoliteMessage), List(BitArray)), Error) {
  list.fold(payload, Ok(#([], [])), fn(tp, bits) {
    use tp <- result.try(tp)
    case
      case bits {
        // These are privileged, and so are immediately decoded.
        // Appoint
        <<0x00, 0x01, _>> -> Ok(True)
        // Dissolve
        <<0x00, 0x02>> -> Ok(True)

        // AnnounceMe
        <<0x00, 0x03, _>> -> Ok(False)

        <<tag:16, _>> -> Error(UnrecognisedMessage(tag:))
        _ -> Error(InvalidMessage)
      }
    {
      Ok(True) ->
        result.map(from_bits(bits), fn(v) {
          pair.map_first(tp, list.prepend(_, this: v))
        })

      Ok(False) -> {
        pair.map_second(tp, list.prepend(_, bits))
        |> Ok
      }
      Error(m) -> Error(m)
    }
  })
}

// Internal helpers ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
fn validate_domain_name_label(label: String) -> Result(Nil, Error) {
  let size = string.byte_size(label)
  case
    { size >= 1 && size <= 63 },
    { string.starts_with(label, "-") || string.ends_with(label, "-") },
    { is_alphanumeric_or_hyphen(string.to_graphemes(label)) }
  {
    False, _, _ -> Error(InvalidLabelLength)
    True, True, _ -> Error(InvalidCharacters)
    True, False, True -> Ok(Nil)
    True, False, False -> Error(InvalidCharacters)
  }
}

fn validate_tld(labels: List(String)) -> Result(Nil, Error) {
  case list.last(labels) {
    Ok(tld) -> {
      case
        string.to_graphemes(tld)
        |> list.all(is_digit)
      {
        True -> Error(InvalidDomainFormat)
        False -> Ok(Nil)
      }
    }
    Error(_) -> Error(InvalidDomainFormat)
  }
}

fn is_alphanumeric_or_hyphen(chars: List(String)) -> Bool {
  list.all(chars, fn(c) { is_lower_alpha(c) || is_digit(c) || c == "-" })
}

fn is_lower_alpha(c: String) -> Bool {
  case c {
    "a"
    | "b"
    | "c"
    | "d"
    | "e"
    | "f"
    | "g"
    | "h"
    | "i"
    | "j"
    | "k"
    | "l"
    | "m"
    | "n"
    | "o"
    | "p"
    | "q"
    | "r"
    | "s"
    | "t"
    | "u"
    | "v"
    | "w"
    | "x"
    | "y"
    | "z" -> True
    _ -> False
  }
}

fn is_digit(c: String) -> Bool {
  case c {
    "0" | "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" -> True
    _ -> False
  }
}

pub fn public_key_parts(key: PublicKey) -> #(KeyAlgorithm, BitArray) {
  #(key.algorithm, key.bits)
}

pub fn signature_parts(signed: Signature) -> #(KeyAlgorithm, BitArray) {
  #(signed.algorithm, signed.bits)
}

fn key_size(algorithm: KeyAlgorithm) -> Int {
  case algorithm {
    SlhDsaSha2256s -> 64
    Ed25519 -> 32
  }
}

fn signature_size(algorithm: KeyAlgorithm) -> Int {
  case algorithm {
    SlhDsaSha2256s -> 29_792
    Ed25519 -> 64
  }
}

fn algorithm_tag(algorithm: KeyAlgorithm) -> Int {
  case algorithm {
    SlhDsaSha2256s -> 0
    Ed25519 -> 1
  }
}

fn encode_entry(value: PoliteMessageSignedBits) -> BitArray {
  let key = encode_key(value.actor)
  let signer = encode_signer(value.signer)
  <<
    key:bits,
    signer:bits,
    algorithm_tag(value.signature.algorithm):8,
    value.signature.bits:bits,
    value.message:bits,
  >>
}

fn encode_signer(signer: Signer) -> BitArray {
  case signer {
    MainSigner -> <<0>>
    DelegateSigner(AppointmentHash(hash)) -> <<1, hash:bits>>
  }
}

fn take_signer(input: BitArray) -> Result(#(Signer, BitArray), Error) {
  case input {
    <<0, rest:bits>> -> Ok(#(MainSigner, rest))
    <<1, hash:bytes-size(32), rest:bits>> ->
      Ok(#(DelegateSigner(AppointmentHash(hash)), rest))
    <<tag:8, _:bits>> if tag > 1 -> Error(UnknownSignerTag(tag))
    _ -> Error(MalformedPackage)
  }
}

fn encode_key(key: PublicKey) -> BitArray {
  <<algorithm_tag(key.algorithm):8, key.bits:bits>>
}

fn take_key(input: BitArray) -> Result(#(PublicKey, BitArray), Error) {
  case input {
    <<tag:8, tail:bits>> -> {
      use algorithm <- result.try(fn(tag: Int) -> Result(KeyAlgorithm, Error) {
        case tag {
          0 -> Ok(SlhDsaSha2256s)
          1 -> Ok(Ed25519)
          _ -> Error(UnknownKeyAlgorithm(tag))
        }
      }(tag))
      let size = key_size(algorithm)
      case tail {
        <<bits:bytes-size(size), rest:bits>> -> {
          use key <- result.map(public_key(algorithm, bits))
          #(key, rest)
        }
        _ -> Error(MalformedPackage)
      }
    }
    _ -> Error(MalformedPackage)
  }
}

// Opaque types ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
pub opaque type InstanceName {
  InstanceName(name: String)
}

pub fn string_to_instance_name(str: String) -> Result(InstanceName, Error) {
  case string.lowercase(str) |> string.remove_suffix(".") {
    "" -> Error(InstanceNameEmpty)
    domain ->
      case string.byte_size(domain) <= 253 {
        False -> Error(InstanceNameTooLong)
        True -> {
          let labels = string.split(domain, ".")
          case list.length(labels) >= 2 {
            False -> Error(InvalidDomainFormat)
            True -> {
              use _ <- result.try(list.try_each(
                labels,
                validate_domain_name_label,
              ))
              use _ <- result.try(validate_tld(labels))
              Ok(InstanceName(domain))
            }
          }
        }
      }
  }
}

pub fn instance_name(s: InstanceName) -> String {
  s.name
}

pub opaque type UserAlias {
  UserAlias(username: String)
}

pub fn string_to_user_alias(v) {
  case
    is_alphanumeric_or_hyphen(string.to_graphemes(v)),
    string.length(v) <= 25
  {
    True, True -> Ok(UserAlias(v))
    False, _ -> Error(UserAliasContainsInvalidCharacters)
    _, False -> Error(UserAliasTooLong)
  }
}

pub fn user_alias(s: UserAlias) {
  s.username
}

pub opaque type PublicKey {
  PublicKey(algorithm: KeyAlgorithm, bits: BitArray)
}

pub opaque type Signature {
  Signature(algorithm: KeyAlgorithm, bits: BitArray)
}

pub fn public_key(
  algorithm: KeyAlgorithm,
  bits: BitArray,
) -> Result(PublicKey, Error) {
  case bit_array.bit_size(bits) == key_size(algorithm) * 8 {
    True -> Ok(PublicKey(algorithm:, bits:))
    False -> Error(PubkeyWithWrongSize)
  }
}

pub fn signature(
  algorithm: KeyAlgorithm,
  bits: BitArray,
) -> Result(Signature, Error) {
  case bit_array.bit_size(bits) == signature_size(algorithm) * 8 {
    True -> Ok(Signature(algorithm:, bits:))
    False -> Error(SignatureWithWrongSize)
  }
}

/// SHA-256 of `appointment_hash_input`, not merely a hash of the delegate key.
pub opaque type AppointmentHash {
  AppointmentHash(bits: BitArray)
}

pub fn appointment_hash(bits: BitArray) -> Result(AppointmentHash, Error) {
  case bit_array.bit_size(bits) == 256 {
    True -> Ok(AppointmentHash(bits))
    False -> Error(InvalidAppointmentHashSize)
  }
}

pub fn appointment_hash_bits(hash: AppointmentHash) -> BitArray {
  hash.bits
}
