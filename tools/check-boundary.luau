--!strict

local Checks = require "@verify/src/checks"
local Policy = require "./checks-policy"
require("./lib/check-cli").finish("check-boundary", Checks.boundary(Policy.boundary))
