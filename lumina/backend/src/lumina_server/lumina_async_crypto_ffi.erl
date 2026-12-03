%% **Lumina > Backend > Erlang Native Implementations >**
%% # Asynchronous cryptography
%%


-module(lumina_async_crypto_ffi).

-export([generate_keypair/0, sign/2, verify/3, generate_slh_dsa_sha2_256s/0,
         sign_slh_dsa_sha2_256s/2, verify_slh_dsa_sha2_256s/3]).

%% Generates an ed25519 keypair, used for the identification and signing of a Lumina user!
generate_keypair() ->
    crypto:generate_key(eddsa, ed25519).

%% Sign a message using ed25519.
sign(Message, PrivateKey) ->
    crypto:sign(eddsa, none, Message, [PrivateKey, ed25519]).

%% Verify a signature on a ed25519 signed message.
verify(Message, Signature, PublicKey) ->
    crypto:verify(eddsa, none, Message, Signature, [PublicKey, ed25519]).

%% Requires OTP with SLH-DSA support and OpenSSL 3.5+. No classical fallback.
generate_slh_dsa_sha2_256s() ->
    crypto:generate_key(slh_dsa_sha2_256s, []).

sign_slh_dsa_sha2_256s(Message, PrivateKey) ->
    crypto:sign(slh_dsa_sha2_256s, none, Message, PrivateKey).

verify_slh_dsa_sha2_256s(Message, Signature, PublicKey)
  when byte_size(PublicKey) =:= 64, byte_size(Signature) =:= 29792 ->
    crypto:verify(slh_dsa_sha2_256s, none, Message, Signature, PublicKey);
verify_slh_dsa_sha2_256s(_, _, _) ->
    false.
