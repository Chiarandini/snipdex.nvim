-- Runs today's NoetherVim snippet health section under :checkhealth.
return { check = function() require("noethervim.health.snippets").check() end }
