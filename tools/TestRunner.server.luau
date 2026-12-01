--!strict
-- Included only by the dedicated test place mapping.
local HttpService = game:GetService("HttpService")
local ServerScriptService = game:GetService("ServerScriptService")
local report = require(ServerScriptService.SYNMODETests).Run()
game:SetAttribute("CoreTestResults", HttpService:JSONEncode(report))
game:SetAttribute("CoreTestStatus", if report.failed == 0 then "Passed" else "Failed")
print(`SYNMODE Core tests: {report.passed} passed, {report.failed} failed, {report.assertions} assertions`)
for _, failure in report.failures do warn(failure) end
