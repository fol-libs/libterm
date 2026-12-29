-- libterm build recipes for oslo make.

local make = oslo.make

local NAME = "libterm"
local VERSION = (function()
  local tag = oslo.run{ "git", "describe", "--tags", "--abbrev=0", capture = true }
  if tag.ok then
    local v = (tag.out or ""):match("^%s*v?([^%s]+)")
    if v then return v end
  end
  local f = io.open("build.fol", "r")
  if f then
    local text = f:read("*a")
    f:close()
    local v = text:match('version%s*=%s*"([^"]+)"')
    if v then return v end
  end
  return "0.1.0"
end)()
local PROFILE = os.getenv("PROFILE") or "release"

local function need(tool, why)
  assert(oslo.run{ "sh", "-c", "command -v " .. tool, capture = true }.ok, why)
end

local function fol_sources()
  local found = oslo.run{ "find", "build.fol", "binds.fol", "src", "test", "-type", "f", "-name", "*.fol", capture = true }
  local files = {}
  for path in (found.out or ""):gmatch("[^\n]+") do
    files[#files + 1] = path
  end
  table.sort(files)
  return files
end

------------------------------------------------------------------ metadata

make.recipe{
  name = "version",
  desc = "what this checkout calls itself",
  run = function() print(("%s v%s"):format(NAME, VERSION)) end,
}

make.recipe{
  name = "release",
  desc = "cut a version: --type patch | minor | major | M.m.p",
  params = { { "--type", desc = "patch | minor | major | M.m.p" } },
  run = function(a)
    need("git-rel", "git-rel is not installed; install it first")
    assert(type(a.type) == "string",
           "which release? make release --type patch|minor|major|M.m.p")
    sh.git("rel", a.type)
  end,
}

make.recipe{
  name = "changelog",
  desc = "regenerate CHANGELOG.md",
  run = function()
    need("git-cliff", "git-cliff is not installed; install it first")
    sh.git("cliff", "-o", "CHANGELOG.md")
  end,
}

---------------------------------------------------------------------------- fol

make.recipe{
  name = "test",
  desc = "run the test suite",
  run = function() sh.fol("code", "test") end,
}
make.alias("t", "test")

make.recipe{
  name = "test-release",
  desc = "compile and run the test suite with PROFILE (default release)",
  run = function() sh.fol("code", "--profile", PROFILE, "test") end,
}
make.alias("tr", "test-release")

make.recipe{
  name = "check",
  desc = "typecheck and verify proofs without building",
  run = function() sh.fol("code", "check") end,
}
make.alias("vet", "check")

make.recipe{
  name = "fmt",
  desc = "format the sources",
  run = function()
    for _, path in ipairs(fol_sources()) do
      sh.fol("tool", "format", path)
    end
  end,
}

make.recipe{
  name = "fmt-check",
  desc = "fail if anything is unformatted",
  run = function()
    local tmp = oslo.run{ "mktemp", "-d", capture = true }
    assert(tmp.ok, "mktemp failed")
    local dir = (tmp.out or ""):match("^%s*(.-)%s*$")
    local dirty = {}
    for i, path in ipairs(fol_sources()) do
      local copy = dir .. "/" .. tostring(i) .. ".fol"
      sh.cp(path, copy)
      local res = oslo.run{ "fol", "tool", "format", copy, capture = true }
      if not res.ok or (res.out or ""):find("changed=true", 1, true) then
        dirty[#dirty + 1] = path
      end
    end
    sh.rm("-rf", dir)
    assert(#dirty == 0, "unformatted files: " .. table.concat(dirty, ", "))
  end,
}

make.recipe{
  name = "clean",
  desc = "remove every build output",
  run = function()
    oslo.run{ "fol", "tool", "clean" }
    sh.rm("-rf", ".fol", NAME)
  end,
}

make.recipe{ name = "verify", desc = "the whole local gate", deps = { "fmt-check", "check", "test" } }
make.alias("v", "verify")
