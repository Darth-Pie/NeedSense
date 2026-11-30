local lu = require("luaunit")
TestSmoke = {}
function TestSmoke:test_namespace_shared() lu.assertEquals(type(NS), "table") end
