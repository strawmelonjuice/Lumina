import gleam/bit_array
import gleam/list
import lumina_messages/did

pub fn base58_vectors_test() {
  let vectors = [
    #(<<>>, ""),
    #(<<0, 0>>, "11"),
    #(<<0, 0, 1>>, "112"),
    #(<<0, 255, 0>>, "1LQX"),
    #("Hello World" |> bit_array.from_string, "JxF12TrwUP45BMd"),
  ]
  list.each(vectors, fn(vector) {
    let #(bytes, text) = vector
    assert did.base58_encode(bytes) == text
    assert did.base58_decode(text) == Ok(bytes)
  })
}

pub fn rejects_non_alphabet_test() {
  list.each(["0", "O", "I", "l", "1 ", "é"], fn(text) {
    assert did.base58_decode(text) == Error(Nil)
  })
}
