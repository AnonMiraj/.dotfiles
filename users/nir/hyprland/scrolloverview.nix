# Scrollable overview (niri-style) via the hyprland-scroll-overview plugin.
#
# Chosen over hyprshell (rejected) and hyprexpo (dead upstream at v0.54.0).
# This is a real plugin, so Hyprland's PLUGIN_API_VERSION check applies: it is
# built from source against this repo's pkgs.hyprland (0.56.2), the same version
# the session runs, which is what makes the API handshake line up.
#
# Loaded via the `plugins` option, which Home Manager renders as
# hl.plugin.load("<pkg>/lib/lib<pname>.so"), so the package must be named
# scrolloverview and install libscrolloverview.so.
#
# The config must go through `settings.config.plugin.*` so it renders as
# `hl.config({ plugin = { scrolloverview = {...} } })`, matching upstream's Lua
# docs. Using `settings.plugin` instead renders `hl.plugin({...})`, and
# `hl.plugin` is a *table*, not a function — Hyprland then dies with
# "attempt to call a table value (field 'plugin')".
#
# Option names were checked against the plugin's Config.cpp registrations
# (plugin:scrolloverview:*) rather than the README, so none are unknown keys.
# Values follow upstream's documented starting point and are cheap to tune.
{pkgs, ...}: let
  scrolloverview = import ../../../pkgs/scrolloverview {
    inherit (pkgs) lib fetchFromGitHub lua5_4;
    inherit (pkgs.hyprlandPlugins) mkHyprlandPlugin;
  };
in {
  wayland.windowManager.hyprland = {
    plugins = [scrolloverview];

    # `settings.config` merges with core.nix's block, so this lands in the same
    # hl.config() call.
    settings.config.plugin.scrolloverview = {
      # 0.1 - 0.9, plugin default 0.5
      scale = 0.5;
      layout = "vertical";
      workspace_gap = 100;
      # 0 = global wallpaper only, 1 = per-workspace only, 2 = both
      wallpaper = 2;
      blur = true;
      # No gesture_distance: it only feeds CScrollOverview::onSwipeUpdate, which
      # needs a touchpad swipe to reach. The overview is bound to SUPER + Tab.

      shadow = {
        enabled = true;
        range = 50;
      };
    };

    # Overview keybinds + the plugin's dynamic-workspaces recipe.
    # The submap has to be declared for the plugin to enter one at all, and
    # declaring it replaces the built-in navigation, so the documented binds are
    # repeated below. See docs/wiki/{Keybind-submap,Dynamic-workspaces}.md.
    extraLuaFiles."scrolloverview-overview" = ''
      local lastWorkspaceScrollBind

      local function table_value(value, ...)
        if value == nil then
          return nil
        end
        for _, key in ipairs({ ... }) do
          local ok, item = pcall(function()
            return value[key]
          end)
          if ok and item ~= nil then
            return item
          end
        end
        return nil
      end

      local function last_workspace_state()
        -- The monitor under the POINTER, because that is the one the wheel acts
        -- on: the plugin routes its own scroll through scrollOverviewAt(cursor)
        -- and create_workspace_at_end focuses this monitor before growing it.
        -- Guard and target must agree, so both use the cursor. Focus can sit on
        -- another monitor (SUPER + SHIFT + H/J/K/L move focus without moving the
        -- pointer) and must not redirect the wheel.
        local monitor = hl.get_monitor_at_cursor() or hl.get_active_monitor()
        if not monitor then
          return false, nil, false
        end

        local activeWorkspace = table_value(monitor, "active_workspace")
        local activeWorkspaceId = table_value(activeWorkspace, "id")
        if type(activeWorkspaceId) ~= "number" or activeWorkspaceId <= 0 then
          return false, nil, false
        end

        local activeWorkspaceWindows = table_value(activeWorkspace, "windows")
        local hasWindows = type(activeWorkspaceWindows) == "number" and activeWorkspaceWindows > 0

        local lastWorkspaceId
        for _, workspace in ipairs(hl.get_workspaces()) do
          local id = table_value(workspace, "id")
          if
            type(id) == "number"
            and id > 0
            and table_value(workspace, "special") ~= true
            and table_value(workspace, "monitor") == monitor
          then
            lastWorkspaceId = math.max(lastWorkspaceId or id, id)
          end
        end

        -- isLast is reported even on an empty trailing workspace, so the bind
        -- stays enabled and the next notch is swallowed here instead of being
        -- handed back to the plugin. A plugin step would navigate off the fresh
        -- workspace and Hyprland culls it once it is no longer active, which is
        -- the "it opens then closes" flicker. Creation, not the guard, is what
        -- checks for windows.
        return activeWorkspaceId == lastWorkspaceId, monitor, hasWindows
      end

      local function create_workspace_at_end()
        local isLastWorkspace, monitor, hasWindows = last_workspace_state()
        if not isLastWorkspace or not monitor or not hasWindows then
          -- Nothing to do: either not at the end, or already sitting on the
          -- fresh trailing workspace (creating again would grow a new empty
          -- workspace on every notch).
          return
        end

        local monitorName = table_value(monitor, "name")

        -- hyprsplit reserves a fixed block of underlying ids per monitor (1-10
        -- for DP-3, 11-20 for HDMI-A-1). Hyprland's `emptynm` selector does
        -- NOT know about those blocks: it starts at the active id and walks
        -- upward until it finds an empty id, so at the end of a full block it
        -- would hand back the first id of the NEXT monitor's block. Focusing
        -- that id grows the wrong monitor's set and hyprsplit then relocates
        -- the workspace. So compute the next free id inside this block here,
        -- mirroring the guard ws_cycle uses.
        local blockSize = 10 -- must match hs.config num_workspaces
        local last
        for _, workspace in ipairs(hl.get_workspaces()) do
          local id = table_value(workspace, "id")
          if
            type(id) == "number"
            and id > 0
            and table_value(workspace, "special") ~= true
            and table_value(table_value(workspace, "monitor"), "name") == monitorName
          then
            last = math.max(last or id, id)
          end
        end

        if not last then
          return
        end

        local limit = (math.floor((last - 1) / blockSize) + 1) * blockSize
        if last >= limit then
          -- Block is full (10 workspaces); there is no next slot to grow into.
          return
        end

        hl.dispatch(hl.dsp.focus({ monitor = monitorName }))
        hl.dispatch(hl.dsp.focus({ workspace = tostring(last + 1) }))
      end

      local function update_last_workspace_scroll_bind()
        if not lastWorkspaceScrollBind then
          return
        end

        local enabled = false
        if hl.get_current_submap() == "scrolloverview" then
          -- Parenthesised so only the first result (isLast) is taken; the
          -- extras (monitor, hasWindows) are for create_workspace_at_end.
          enabled = (last_workspace_state())
        end

        lastWorkspaceScrollBind:set_enabled(enabled)
      end

      hl.define_submap("scrolloverview", function()
        hl.bind("left", hl.plugin.scrolloverview.navigate("left"))
        hl.bind("right", hl.plugin.scrolloverview.navigate("right"))
        hl.bind("up", hl.plugin.scrolloverview.navigate("up"))
        hl.bind("down", hl.plugin.scrolloverview.navigate("down"))
        hl.bind("return", hl.plugin.scrolloverview.overview("select"))
        hl.bind("escape", hl.plugin.scrolloverview.overview("off"))
        hl.bind("mouse:272", function()
          hl.dispatch(hl.plugin.scrolloverview.overview("select"))
          hl.dispatch(hl.plugin.scrolloverview.window("select"))
          hl.dispatch(hl.plugin.scrolloverview.overview("off"))
        end, { mouse = true })
        hl.bind("mouse:274", hl.plugin.scrolloverview.window("close"), { mouse = true })

        lastWorkspaceScrollBind = hl.bind("mouse_down", create_workspace_at_end)
        lastWorkspaceScrollBind:set_enabled(false)

        -- SUPER + wheel moves to the next/previous workspace, matching the
        -- global SUPER + wheel binds outside the overview. ws_cycle already
        -- lands on a fresh empty workspace past the last occupied one, so the
        -- old last-workspace special case here is no longer needed.
        -- Pass the cursor monitor so SUPER + wheel walks the strip the pointer
        -- is over, the same one the unmodified wheel acts on. The global
        -- SUPER + wheel binds call ws_cycle without it and keep using focus.
        hl.bind("SUPER + mouse_down", function()
          ws_cycle(1, hl.get_monitor_at_cursor())
        end, { auto_consuming = true })
        hl.bind("SUPER + mouse_up", function()
          ws_cycle(-1, hl.get_monitor_at_cursor())
        end, { auto_consuming = true })
      end)

      hl.on("workspace.active", update_last_workspace_scroll_bind)
      hl.on("workspace.created", update_last_workspace_scroll_bind)
      hl.on("workspace.removed", update_last_workspace_scroll_bind)
      hl.on("workspace.move_to_monitor", update_last_workspace_scroll_bind)
      hl.on("window.open", update_last_workspace_scroll_bind)
      hl.on("window.close", update_last_workspace_scroll_bind)
      hl.on("window.move_to_workspace", update_last_workspace_scroll_bind)
      hl.on("monitor.focused", update_last_workspace_scroll_bind)
      hl.on("keybinds.submap", update_last_workspace_scroll_bind)

      hl.timer(update_last_workspace_scroll_bind, {
        timeout = 50,
        type = "repeat",
      })

      update_last_workspace_scroll_bind()
    '';
  };
}
