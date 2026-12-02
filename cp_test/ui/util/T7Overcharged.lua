EnableGlobals();

require("ui.util.T7OverchargedUtil")

local DISABLE_NATIVE = false

-- Initialize everything, table needs to have the following properties:
--    mapname or modname: Enables debug mode and hot reloading when launched via the launcher
--    filespath: The path to the mod or map files that will be used for hot reloading eg [[.\maps\zm_factory\]]
--    workshopid: The id of the workshop item so the dll can be found
--    discordAppId: The application id of the discord app, can be found here https://discord.com/developers/applications/
--    showExternalConsole: Whether to show external console when launching the game
function InitializeT7Overcharged(options)
    if DISABLE_NATIVE then return false end
    if T7Overcharged then return false end

    local debug = options.debug == true
    if options.mapname and Engine.GetCurrentMap() == options.mapname or
        options.modname and Engine.UsingModsUgcName() == options.modname then
        debug = true
    end

    -- The path that we copy the dll's from
    local dllPath = debug and options.filespath .. [[zone\]] or [[..\..\workshop\content\311210\]] .. options.workshopid .. "\\"
    local dll = "T7Overcharged.dll"

    SafeCall(function()
      EnableGlobals()
      local dllInit = require("package").loadlib(dllPath..dll, "init")

      -- Check if the dll was properly loaded
      if not dllInit then
        Engine.ComError( Enum.errorCode.ERROR_UI, "Unable to initialize T7Overcharged install the latest VCRedist" )
        return
      end

      -- Execute the dll
      dllInit()
    end)

    if not T7Overcharged then return false end

    UIErrorHash.Remove()
    if options.discordAppId then
      DiscordRPC.Enable(options.discordAppId)
    end
    if options.showExternalConsole and debug then
      Console.ShowExternalConsole()
    end
    
    if debug then
      HotReload.Start(options.filespath)
    end
end

function InitializeT7OverchargedLuaOnly(options)
    if DISABLE_NATIVE then return false end
    if T7Overcharged then return false end

    local debug = options.debug == true
    if options.mapname and Engine.GetCurrentMap() == options.mapname or
        options.modname and Engine.UsingModsUgcName() == options.modname then
        debug = true
    end

    local dllPath = debug and options.filespath .. [[zone\]] or [[..\..\workshop\content\311210\]] .. options.workshopid .. "\\"
    local dll = "T7Overcharged.dll"
    local initialized = false

    SafeCall(function()
      EnableGlobals()
      local dllInit = require("package").loadlib(dllPath..dll, "init_lua_only")
      if not dllInit then
        return
      end
      initialized = dllInit() == 1
    end)

    if not initialized then return false end

    T7Overcharged = true
    return true
end
