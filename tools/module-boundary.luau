--!strict

local create = require "@verify/src/checks/boundary-lint"
local Policy = require "./checks-policy"
return create { Policy.boundary }
