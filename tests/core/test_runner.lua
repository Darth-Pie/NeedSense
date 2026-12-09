-- tests/run.lua's argument rule: a leading mode word is the runner's, and
-- everything after it goes to LuaUnit (test names, -p patterns, -v ...).
local lu = require("luaunit")

TestRunnerArgs = {}

function TestRunnerArgs:test_core_passes_every_argument_to_luaunit()
  local mode, rest = RUNNER.splitArgs({ "TestSmoke", "-v" })
  lu.assertNil(mode)
  lu.assertEquals(rest, { "TestSmoke", "-v" })
end

function TestRunnerArgs:test_no_arguments_is_core_with_nothing_for_luaunit()
  local mode, rest = RUNNER.splitArgs({})
  lu.assertNil(mode)
  lu.assertEquals(rest, {})
end

function TestRunnerArgs:test_each_mode_word_is_taken_off_the_front()
  for _, word in ipairs({ "game", "realdata" }) do
    local mode, rest = RUNNER.splitArgs({ word, "TestInspect" })
    lu.assertEquals(mode, word)
    lu.assertEquals(rest, { "TestInspect" })
  end
end

-- The probe addon and its test mode left the repository on 2026-12-09.
function TestRunnerArgs:test_probe_is_no_longer_a_mode()
  local mode, rest = RUNNER.splitArgs({ "probe" })
  lu.assertNil(mode)
  lu.assertEquals(rest, { "probe" })
end

function TestRunnerArgs:test_a_mode_alone_leaves_nothing_for_luaunit()
  local mode, rest = RUNNER.splitArgs({ "game" })
  lu.assertEquals(mode, "game")
  lu.assertEquals(rest, {})
end

function TestRunnerArgs:test_options_and_several_names_after_a_mode_keep_their_order()
  local mode, rest = RUNNER.splitArgs({ "game", "-p", "loot", "TestInspect", "TestToc.test_x" })
  lu.assertEquals(mode, "game")
  lu.assertEquals(rest, { "-p", "loot", "TestInspect", "TestToc.test_x" })
end

function TestRunnerArgs:test_a_mode_word_after_the_first_argument_is_a_test_name()
  local mode, rest = RUNNER.splitArgs({ "TestSmoke", "game" })
  lu.assertNil(mode)
  lu.assertEquals(rest, { "TestSmoke", "game" })
end

function TestRunnerArgs:test_the_interpreter_and_script_entries_are_not_arguments()
  local mode, rest = RUNNER.splitArgs({ [-1] = "luajit", [0] = "tests/run.lua", "game", "TestInspect" })
  lu.assertEquals(mode, "game")
  lu.assertEquals(rest, { "TestInspect" })
end

function TestRunnerArgs:test_the_given_table_is_left_as_it_was()
  local argv = { "game", "TestInspect" }
  RUNNER.splitArgs(argv)
  lu.assertEquals(argv, { "game", "TestInspect" })
end
