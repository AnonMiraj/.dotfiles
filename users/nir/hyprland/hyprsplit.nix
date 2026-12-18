# Per-monitor workspace sets, via the hyprsplit lua library.
#
# Hyprland has a single global workspace pool, so "workspace 1 on each monitor"
# is not expressible with plain config. hyprsplit is the purpose-built answer:
# it reserves a block of underlying workspace ids per monitor while presenting
# 1..num_workspaces on each one.
#
# Why this is low risk despite being a workspace rewrite:
#   - It is PURE LUA, not a C++ plugin. It only calls documented hl.* functions,
#     so there is no PLUGIN_API_VERSION handshake and nothing to crash the
#     compositor on a Hyprland update.
#   - Upstream requires Hyprland >= 0.55.0; this repo runs 0.56.2.
#   - hyprsplit.dsp.focus() returns a closure and resolves the active monitor
#     INSIDE it, i.e. at dispatch time. If it resolved at bind time every bind
#     would target whichever monitor happened to be focused at login.
#
# The C++ plugin of the same name (still what pkgs.hyprlandPlugins.hyprsplit
# builds) is deprecated upstream and deliberately not used.
{
  pkgs,
  lib,
  ...
}: let
  # Kanji numerals for the ten workspaces each monitor gets. Workspace 10 maps
  # to the `0` key, so the tenth label is 十 (ten).
  labels = ["一" "二" "三" "四" "五" "六" "七" "八" "九" "十"];

  # Same owner/repo/rev as nixpkgs' hyprlandPlugins.hyprsplit, so the hash is
  # reused rather than fetched blind.
  hyprsplit = pkgs.fetchFromGitHub {
    owner = "shezdy";
    repo = "hyprsplit";
    rev = "6b00b677d8905fb38779c91e12d6294e0e586a44";
    hash = "sha256-PaoUtmk+qIP/ESdxkxnY7mUMpMHjix88qu22R5GLQqE=";
  };
in {
  # Lands at ~/.config/hypr/hyprsplit/init.lua. Home Manager adds
  # $XDG_CONFIG_HOME/hypr/?/init.lua to package.path, so require("hyprsplit")
  # resolves without any path juggling.
  xdg.configFile."hypr/hyprsplit/init.lua".source = "${hyprsplit}/init.lua";

  # Home Manager emits extraLuaFiles requires BEFORE the settings block, so this
  # runs before the hl.bind() calls generated from binds.nix. `hs` is therefore
  # deliberately a global, not a local: a local would not be visible to those
  # later calls in the same generated chunk.
  wayland.windowManager.hyprland.extraLuaFiles."hyprsplit-init" = ''
    hs = require("hyprsplit")

    hs.config({
      num_workspaces = 10,
      -- false: emptied workspaces are destroyed, normalize() renumbers the rest
      persistent_workspaces = false,
    })

    -- Order matters: the first monitor gets the lowest block. Match by
    -- description so DP-3/DP-2 connector renaming after GPU/cable changes
    -- does not swap workspace blocks.
    hs.monitor_priority({
      "ASUSTek COMPUTER INC VG27AQL5A W7LMQS064468",
      "Samsung Electric Company LC27G5xT HK2W300032",
    })

    -- workspace_rule's default_name only takes effect when a workspace is
    -- CONSTRUCTED (see CWorkspace's constructor), so workspaces that already
    -- existed when the rule was added keep their numeric name. Re-apply on
    -- each reload, iterating real workspaces so absent ids are never touched.
    local LABELS = { ${lib.concatMapStringsSep ", " (l: "\"${l}\"") labels} }
    local function label_workspaces()
      for _, w in ipairs(hl.get_workspaces()) do
        local id = w.id
        if id and id >= 1 then
          -- works modulo the block size, so both monitors get the same ten
          local idx = ((id - 1) % 10) + 1
          hl.dispatch(hl.dsp.workspace.rename({ workspace = tostring(id), name = LABELS[idx] }))
        end
      end
    end
    hl.on("config.reloaded", label_workspaces)
    label_workspaces()

    -- niri-style dynamic workspaces: normalize() closes a hole by moving each
    -- workspace down to its rank position, with hl.dsp.workspace.change_id so
    -- the workspace keeps its windows and layout.
    local NUM_WORKSPACES = 10 -- must match hs.config num_workspaces
    local normalizing = false

    local function live_ids()
      local ids = {}
      for _, w in ipairs(hl.get_workspaces()) do
        -- special workspaces have negative ids and never take part in this
        if w ~= nil and w.id ~= nil and w.id >= 1 then
          table.insert(ids, w.id)
        end
      end
      table.sort(ids)
      return ids
    end

    local function normalize()
      if normalizing then
        return
      end
      normalizing = true

      local rank = {}
      local changed = false
      for _, id in ipairs(live_ids()) do
        local base = math.floor((id - 1) / NUM_WORKSPACES)
        rank[base] = (rank[base] or 0) + 1
        local target = base * NUM_WORKSPACES + rank[base]
        if id ~= target then
          hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(id), id = target }))
          changed = true
        end
      end

      if changed then
        label_workspaces()
      end

      normalizing = false
    end


    -- debounced: workspace.created fires before the workspace is queryable
    local pending_normalize = nil
    local function schedule_normalize()
      if pending_normalize ~= nil then
        return
      end
      pending_normalize = hl.timer(function()
        pending_normalize = nil
        normalize()
      end, { timeout = 150, type = "oneshot" })
    end

    hl.on("config.reloaded", normalize)
    hl.on("workspace.created", schedule_normalize)
    hl.on("workspace.removed", schedule_normalize)
    hl.on("monitor.focused", schedule_normalize)
    hl.on("window.open", schedule_normalize)
    hl.on("window.move_to_workspace", schedule_normalize)
    hl.on("window.close", schedule_normalize)

    -- ws_cycle walks what the wheel is meant to reach: the workspaces that hold
    -- windows, plus one empty slot past the last of them, then wraps. With 1 and
    -- 2 open, down goes 1 -> 2 -> 3 (fresh and empty) -> 1. Empty workspaces
    -- left behind are skipped again once they are no longer the trailing slot.
    --
    -- `monitor` is optional and both wheel call sites pass the monitor under
    -- the pointer (binds.nix for the global SUPER + wheel, scrolloverview.nix
    -- inside the overview submap): the wheel walks the strip it points at,
    -- matching the plugin's own scrollOverviewAt(cursor) routing. Without an
    -- argument the focused monitor is used, so a keyboard caller can never
    -- accidentally follow the pointer.
    ws_cycle = function(step, monitor)
      monitor = monitor or hl.get_active_monitor()
      if monitor == nil then
        return
      end

      local occupied, existing = {}, {}
      for _, id in ipairs(live_ids()) do
        local ws = hl.get_workspace(id)
        if ws ~= nil and ws.monitor ~= nil and ws.monitor.name == monitor.name then
          table.insert(existing, id)
          if ws.windows ~= nil and ws.windows > 0 then
            table.insert(occupied, id)
          end
        end
      end

      -- Nothing holds a window: fall back to plain cycling over what exists.
      local ring = occupied
      if #occupied == 0 then
        ring = existing
      else
        -- The empty slot past the last occupied workspace, unless that id would
        -- land in the next monitor's block (hyprsplit reserves NUM_WORKSPACES
        -- ids per monitor, see hs.config above).
        local last = occupied[#occupied]
        local limit = (math.floor((last - 1) / NUM_WORKSPACES) + 1) * NUM_WORKSPACES
        if last < limit then
          table.insert(ring, last + 1)
        end
      end
      if #ring == 0 then
        return
      end

      local active = monitor.active_workspace and monitor.active_workspace.id
      local index = nil
      for i, id in ipairs(ring) do
        if id == active then
          index = i
        end
      end

      local next_index = index ~= nil and ((index - 1 + step) % #ring) + 1 or (step > 0 and 1 or #ring)
      -- A new workspace is created on the focused monitor, which may differ
      -- from the monitor under the pointer when scrolling over an inactive one.
      hl.dispatch(hl.dsp.focus({ monitor = monitor.name }))
      hl.dispatch(hl.dsp.focus({ workspace = tostring(ring[next_index]) }))
    end

    -- Workspaces of one monitor, ascending.
    local function monitor_ids(monitor)
      local ids = {}
      for _, id in ipairs(live_ids()) do
        local ws = hl.get_workspace(id)
        if ws ~= nil and ws.monitor ~= nil and ws.monitor.name == monitor.name then
          table.insert(ids, id)
        end
      end
      return ids
    end

    -- The monitor the keys act on is the FOCUSED one. Using the monitor under the
    -- cursor instead makes every key follow the pointer, so SUPER + 2 with the
    -- pointer parked on the other screen goes to the wrong monitor.
    local function keyed_monitor()
      return hl.get_active_monitor()
    end

    -- Absolute keys address the n-th workspace that EXISTS on that monitor, not
    -- the raw id n. Asking for an id that does not exist makes Hyprland create it
    -- on the spot, which the bar paints for a frame before normalize() renumbers
    -- it away - that is the "goes to 5 then to 3" flicker. Past the end of the
    -- strip the key creates the NEXT workspace instead of id n: with two open,
    -- SUPER + 4 lands on a fresh 3, so there is no gap for normalize() to close.
    local function slot_id(n)
      local monitor = keyed_monitor()
      if monitor == nil then
        return nil
      end

      local ids = monitor_ids(monitor)
      if n <= #ids then
        return ids[n]
      end
      if #ids == 0 then
        return nil
      end
      return ids[#ids] + 1
    end

    ws_focus = function(n)
      local id = slot_id(n)
      if id ~= nil then
        hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
      end
    end

    ws_move = function(n, follow)
      local id = slot_id(n)
      local window = hl.get_active_window()
      if id == nil or window == nil then
        return
      end
      hl.dispatch(hl.dsp.window.move({
        window = window,
        workspace = tostring(id),
        follow = follow == true,
      }))
    end
  '';

  # Label the reserved ids with kanji numerals so the workspace indicator reads
  # the same on both monitors. hyprsplit reserves global ids (1-10 for DP-3,
  # 11-20 for HDMI-A-1) but the user-facing numbering is 1..10 per monitor, so
  # each block gets the same ten labels.
  #
  # `default_name` is the declarative way to do this - no runtime rename, and
  # it applies whenever a workspace is created. The duplicated labels are
  # display-only: nothing references these workspaces by name any more (the old
  # name:browser / name:chat selectors are gone), so there is no ambiguity to
  # resolve.
  #
  # Note this is cosmetic only. It does not change which ids hyprsplit uses.
  wayland.windowManager.hyprland.settings.workspace_rule =
    lib.concatMap (
      block:
        lib.imap0 (
          i: kanji: {
            workspace = toString (block * 10 + i + 1);
            default_name = kanji;
          }
        )
        labels
    )
    [0 1];
}
