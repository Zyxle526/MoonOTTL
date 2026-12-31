///|
fn fingerprint(name : String, data : Bytes) -> @model.Value {
  match name {
    "FNV" => Integer(@fnv.fnv(data).reinterpret_as_int64())
    "Murmur3Hash" => {
      let (h, _) = @murmur3.murmur3(data, kind=X86_32)
      Text(@hex.encode(h.to_le_bytes()[:4]))
    }
    "Murmur3Hash128" => {
      let (a, b) = @murmur3.murmur3(data)
      Text(@hex.encode(a.to_le_bytes()) + @hex.encode(b.to_le_bytes()))
    }
    "XXH3" => Text(@hex.encode(@xxhash.xxh3(data).to_be_bytes()))
    _ => {
      let (hi, lo) = @xxhash.xxh128(data)
      Text(@hex.encode(hi.to_be_bytes()) + @hex.encode(lo.to_be_bytes()))
    }
  }
}

///|
/// RFC 9562. Fail closed on hosts without a secure entropy source.
fn random_id(v7 : Bool, entropy : ((Int32) -> Bytes?)?) -> String raise Fault {
  let source = entropy.unwrap_or(@env.rand)
  guard source(16) is Some(random) && random.length() == 16 else { raise Fault }
  let ms = @env.now().to_be_bytes()
  let bytes = Bytes::makei(16, i => {
    match i {
      0..<=5 if v7 => ms[i + 2]
      6 => (random[i] & 0x0F) | (if v7 { 0x70 } else { 0x40 })
      8 => (random[i] & 0x3F) | 0x80
      _ => random[i]
    }
  })
  @hex.encode(bytes[:4]) +
  "-" +
  @hex.encode(bytes[4:6]) +
  "-" +
  @hex.encode(bytes[6:8]) +
  "-" +
  @hex.encode(bytes[8:10]) +
  "-" +
  @hex.encode(bytes[10:])
}
