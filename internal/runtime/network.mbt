///|
fn network(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise {
  let s = text_arg(args[0], ctx)
  if name == "URL" {
    if s.is_empty() {
      raise Fault
    }
    let m : Map[String, @model.Value] = Map([])
    if s.has_prefix("?") {
      let pairs = @url.decode_query(s[1:])
      for (k, v) in pairs {
        if m.get(k) is Some(List(items)) {
          items.push(Text(v))
        } else {
          m[k] = List([Text(v)])
        }
      }
      return Object({ "query": Object(m) })
    }
    let url = @url.parse(s)
    m["url.original"] = Text(s)
    m["url.domain"] = Text(url.host.unwrap_or(""))
    m["url.path"] = Text(@percent.decode(url.path))
    m["url.scheme"] = Text(url.scheme.unwrap_or(""))
    if url.port is Some(n) {
      m["url.port"] = Integer(n.to_int().to_int64())
    }
    if url.query is Some(q) && !q.is_empty() {
      m["url.query"] = Text(q)
    }
    if url.fragment is Some(f) && !f.is_empty() {
      m["url.fragment"] = Text(@percent.decode(f))
    }
    return Object(m)
  }
  if name == "IsInCIDR" {
    guard @syntax.ip(s) is Some(raw) else { return Flag(false) }
    let addr = unmap_ipv4(raw)
    guard args[1] is ListLiteral(networks) else { raise Fault }
    for net in networks {
      guard @syntax.subnet(text_arg(net, ctx)) is Some((network, bits)) else {
        raise Fault
      }
      let prefix = if bits >= 96 { unmap_ipv4(network) } else { network }
      let n = bits - (network.length() - prefix.length()) * 8
      if addr.length() != prefix.length() {
        continue
      }
      let mut hit = true
      for i in 0..<n {
        let mask = 1 << (7 - i % 8)
        if (addr[i / 8].to_int() & mask) != (prefix[i / 8].to_int() & mask) {
          hit = false
          break
        }
      }
      if hit {
        return Flag(true)
      }
    }
    return Flag(false)
  }
  guard @syntax.ip(s) is Some(src) &&
    @syntax.ip(text_arg(args[2], ctx)) is Some(dst) else {
    raise Fault
  }
  let a = port(args[1], ctx)
  let b = port(args[3], ctx)
  let seed = if args[5] is Missing { 0 } else { port(args[5], ctx) }
  let proto : Byte = if args[4] is Missing {
    6
  } else {
    match text_arg(args[4], ctx).to_upper() {
      "TCP" => 6
      "UDP" => 17
      "ICMP" => 1
      "ICMP6" => 58
      "RSVP" => 46
      "SCTP" => 132
      _ => raise Fault
    }
  }
  let swap = src.compare(dst) > 0 || (src == dst && a > b)
  let hash = @sha1.Sha1()
  hash.update_byte((seed >> 8).to_byte())
  hash.update_byte(seed.to_byte())
  hash.update(if swap { dst } else { src })
  hash.update(if swap { src } else { dst })
  hash.update_byte(proto)
  hash.update_byte(0)
  for p in (if swap { [b, a] } else { [a, b] }) {
    hash.update_byte((p >> 8).to_byte())
    hash.update_byte(p.to_byte())
  }
  Text("1:" + @base64.encode(hash.finish()))
}

///|
fn port(arg : @syntax.Operand, ctx : Working) -> Int32 raise Fault {
  guard read(arg, ctx) is Some(Integer(n)) && n >= 0L && n <= 65535L else {
    raise Fault
  }
  n.to_int()
}

///|
/// net.IPNet.Contains treats IPv4-mapped addresses as four-byte IPv4.
fn unmap_ipv4(b : Bytes) -> Bytes {
  if b.length() == 16 &&
    b[:12] == b"\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xff\xff"[:] {
    b[12:].to_owned()
  } else {
    b
  }
}
