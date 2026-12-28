--!strict
local process = require "@std/process"
process.exit(require("@verify/src/checks").bloatCli(process.args))
