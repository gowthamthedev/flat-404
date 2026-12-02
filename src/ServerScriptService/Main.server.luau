-- Server entry point. All the real logic lives in the Modules folder.
local GameManager = require(script.Parent:WaitForChild("Modules"):WaitForChild("GameManager"))
GameManager.start()
