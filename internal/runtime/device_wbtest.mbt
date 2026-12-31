///|
test "ua rules compiled" {
  ignore(user_agent("unknown"))
  inspect(cached_rules.length(), content="567")
}
