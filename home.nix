{
  config,
  lib,
  pkgs,
  zen-browser,
  spicetify-nix,
  end4-pC,
  ...
}:

let
  # php 8.4 plus the Symfony extras missing from nixpkgs' default extension set
  # (pdo_pgsql, intl, mbstring, xml, curl, zip, opcache, sodium are already on).
  # Composer is bound to this same php.
  php84Symfony = pkgs.php84.withExtensions (
    { enabled, all }: enabled ++ [ all.apcu all.xsl ]
  );

  # end4-pC source (pinned flake input) with our local fixes baked in at build time.
  end4pCPatched = pkgs.applyPatches {
    name = "end4-pC-patched";
    src = end4-pC;
    postPatch = ''
      sed -i "s/primary_paletteKeyColor/primaryPaletteKeyColor/" scripts/colors/generate_colors_material.py
      sed -i 's|const cropBase = `magick |const cropBase = `magick png:|' modules/common/utils/ScreenshotAction.qml
      sed -i '/function screenshot() {/,/^    }/ s/if (Persistent.states.record.enable) {/{/' modules/ii/regionSelector/RegionSelector.qml
    '';
  };

  # Fish fallback with the same setup as zsh: session env, PATH, aliases,
  # zoxide/fzf, matugen colours and the fetch animation. starship is already
  # set up by end-4's config.fish. Shipped as a vendor_conf.d package because
  # copyIllogicalImpulseConfigs wipes ~/.config/fish on every activation.
  # Env vars, sessionPath and aliases are generated from the zsh/home-manager
  # options, so they stay in sync.
  fishZshParity = pkgs.writeTextDir "share/fish/vendor_conf.d/zsh-parity.fish" ''
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: value: "set -gx ${name} ${lib.escapeShellArg (toString value)}"
      ) config.home.sessionVariables
    )}

    ${lib.concatMapStringsSep "\n" (p: ''fish_add_path --global --path --append "${p}"'') config.home.sessionPath}
    fish_add_path --global --path --move "$HOME/.local/bin"

    if status is-interactive
        for seq_file in ~/.cache/matugen/sequences ~/.cache/wal/sequences ~/.cache/wallust/sequences
            test -f $seq_file; and command cat $seq_file
        end

        set -g fish_color_autosuggestion brblack --bold

        ${lib.concatStringsSep "\n    " (
          lib.mapAttrsToList (
            name: value: "alias ${name} ${lib.escapeShellArg value}"
          ) config.programs.zsh.shellAliases
        )}

        ${pkgs.zoxide}/bin/zoxide init fish | source
        ${pkgs.fzf}/bin/fzf --fish | source

        if command -q fetch; and isatty stdout; and set -q WAYLAND_DISPLAY
            fetch
        end
    end
  '';

  gcalNotifyPython = pkgs.python3.withPackages (ps: [
    ps.icalendar
    ps.recurring-ical-events
  ]);

  # JDKs Gradle may pick for toolchains; add a version here to make it discoverable
  gradleJdks = [
    pkgs.jdk17
    pkgs.jdk21
  ];
in
{
  home.username = "cocofioren";
  home.homeDirectory = "/home/cocofioren";
  home.stateVersion = "26.05";

  home.activation.writeMyHyprKeybinds = lib.hm.dag.entryAfter [ "copyIllogicalImpulseConfigs" ] ''
        mkdir -p "$HOME/.config/hypr/custom"
        # The shell binds SUPER+B to the left AI sidebar; it collides with our SUPER+B -> brave, so drop it.
        sed -i '/hl.bind("SUPER + B"/d' "$HOME/.config/hypr/hyprland/keybinds.lua"
        cat > "$HOME/.config/hypr/custom/keybinds.lua" << 'LUAEOF'
    local mainMod = "SUPER"

    hl.config({
      input = {
        kb_layout = "fr",
        touchpad = {
          clickfinger_behavior = true,
          natural_scroll = true,
        },
      },
    })

    hl.unbind(mainMod .. "+RETURN")
    hl.unbind(mainMod .. "+Return")
    hl.bind(mainMod .. "+RETURN", hl.dsp.exec_cmd("kitty"))
    hl.unbind(mainMod .. "+A")
    hl.bind(mainMod .. "+A", hl.dsp.exec_cmd("qs -c end4-pC ipc call sidebarLeft toggle"), { description = "Left sidebar" })
    hl.unbind(mainMod .. "+N")
    hl.bind(mainMod .. "+N", hl.dsp.exec_cmd("kitty -e nvim"), { description = "Neovim" })
    hl.unbind(mainMod .. "+P")
    hl.bind(mainMod .. "+P", hl.dsp.exec_cmd("qs -c end4-pC ipc call sidebarRight toggle"), { description = "Right sidebar" })
    hl.bind(mainMod .. "+L", hl.dsp.exec_cmd("qs -c end4-pC ipc call lock activate"), { description = "Lock screen" })
    hl.bind(mainMod .. "+Escape", hl.dsp.exec_cmd("qs -c end4-pC ipc call settingsToggle"), { description = "Settings" })
    hl.bind(mainMod .. "+comma", hl.dsp.exec_cmd("qs -c end4-pC ipc call bar toggle"), { description = "Toggle bar" })
    hl.bind(mainMod .. "+SHIFT+R", hl.dsp.exec_cmd("pkill -f 'qs-wrapped -c end4-[p]C' || true; sleep 1; pkill -9 -f 'qs-wrapped -c end4-[p]C' || true; qs -c end4-pC >/dev/null 2>&1 &"), { description = "Reload shell" })
    hl.unbind(mainMod .. "+S")
    hl.bind(mainMod .. "+S",
      hl.dsp.exec_cmd([[qs -p ~/.config/quickshell/end4-pC ipc call region screenshot]]),
      { description = "Screenshot region" })
    hl.bind(mainMod .. "+V", hl.dsp.window.float({ action = "toggle" }))
    hl.bind(mainMod .. "+F", hl.dsp.window.fullscreen({ action = "toggle" }))
    hl.unbind(mainMod .. "+SHIFT+F") -- end-4 default is "Fullscreen spoof"
    hl.bind(mainMod .. "+SHIFT+F", hl.dsp.exec_cmd("sh -c 'hyprctl clients | grep -q \"class: spotify\" && hyprctl dispatch focuswindow class:spotify || spotify'"), { description = "Spotify: open or focus" })
    hl.bind(mainMod .. "+ALT+left",  hl.dsp.window.swap({ direction = "left" }))
    hl.bind(mainMod .. "+ALT+right", hl.dsp.window.swap({ direction = "right" }))
    hl.bind(mainMod .. "+ALT+up",    hl.dsp.window.swap({ direction = "up" }))
    hl.bind(mainMod .. "+ALT+down",  hl.dsp.window.swap({ direction = "down" }))
    hl.bind(mainMod .. "+SHIFT+left",  hl.dsp.window.move({ direction = "left" }))
    hl.bind(mainMod .. "+SHIFT+right", hl.dsp.window.move({ direction = "right" }))
    hl.bind(mainMod .. "+SHIFT+up",    hl.dsp.window.move({ direction = "up" }))
    hl.bind(mainMod .. "+SHIFT+down",  hl.dsp.window.move({ direction = "down" }))
    hl.bind(mainMod .. "+Q", hl.dsp.window.close())
    hl.bind(mainMod .. "+SPACE", hl.dsp.exec_cmd("rofi -show drun"))
    hl.unbind(mainMod .. "+E")
    hl.bind(mainMod .. "+E", hl.dsp.exec_cmd("nautilus"), { description = "Files: Nautilus" })
    hl.bind(mainMod .. "+Y", hl.dsp.exec_cmd("kitty -1 fish -c yazi"), { description = "Files: Yazi" })
    hl.bind(mainMod .. "+B", hl.dsp.exec_cmd("brave"))
    hl.bind(mainMod .. "+ALT+C", hl.dsp.exec_cmd("brave --app=https://copilot.microsoft.com"), { description = "Microsoft Copilot" })
    hl.unbind(mainMod .. "+W")
    hl.bind(mainMod .. "+W", hl.dsp.exec_cmd("brave"))
    hl.bind(mainMod .. "+SHIFT+1", hl.dsp.window.move({ workspace = "1", follow = true }))
    hl.bind(mainMod .. "+SHIFT+2", hl.dsp.window.move({ workspace = "2", follow = true }))
    hl.bind(mainMod .. "+right", hl.dsp.window.cycle_next({ next = true }))
    hl.bind(mainMod .. "+left",  hl.dsp.window.cycle_next({ false }))
    hl.bind(mainMod .. "+down",  hl.dsp.window.cycle_next({ next = true }))
    hl.bind(mainMod .. "+up",    hl.dsp.window.cycle_next({ false }))
    for i = 1, 10 do
      hl.bind(mainMod .. "+F" .. i, hl.dsp.window.move({ workspace = tostring(i), follow = true }))
    end
    LUAEOF
        chmod u+w "$HOME/.config/hypr/custom/keybinds.lua"

        cat > "$HOME/.config/hypr/custom/variables.lua" << 'LUAEOF'
    hl.env("qsConfig", "end4-pC")
    browser = "brave"
    LUAEOF
        chmod u+w "$HOME/.config/hypr/custom/variables.lua"

        cat > "$HOME/.config/hypr/custom/late.lua" << 'LUAEOF'
    hl.config({
      input = {
        kb_layout = "fr",
        touchpad = {
          natural_scroll = true,
        },
        sensitivity = 0.5,
        accel_profile = "flat",
      },
    })

    -- Glassmorphism: translucent windows with strong blur (loaded last, wins over shell defaults)
    hl.config({
      decoration = {
        active_opacity = 0.92,
        inactive_opacity = 0.8,
        blur = {
          size = 10,
          ignore_opacity = true,
        },
      },
    })

    -- Kitty asks to be maximized when it opens next to a maximized window; ignore that so it tiles.
    hl.window_rule({ match = { class = "^(kitty)$" }, suppress_event = "maximize" })

    -- Brave: full opacity when active, like every other window when inactive
    hl.window_rule({ match = { class = "^(brave-browser)$" }, opacity = "1 0.8" })
    hl.window_rule({ match = { class = "^(brave)$" }, opacity = "1 0.8" })

    -- Spotify: translucent glass player — blurred wallpaper shows through
    hl.window_rule({ match = { class = "^(spotify)$" }, opacity = "0.86 0.82" })

    -- btop: much more transparent so the blur shows through its very dark UI
    hl.window_rule({ match = { title = "^btop$" }, opacity = "0.55 0.45" })

    -- Rofi launcher: blur behind it like the shell layers, clipped to its rounded shape
    hl.layer_rule({ match = { namespace = "rofi" }, blur = true, ignore_alpha = 0.1 })

    hl.gesture({
        fingers = 3,
        direction = "left",
        action = function()
            hl.dispatch(hl.dsp.focus({ workspace = "+1" }))
        end
    })
    hl.gesture({
        fingers = 3,
        direction = "right",
        action = function()
            hl.dispatch(hl.dsp.focus({ workspace = "-1" }))
        end
    })
    LUAEOF
        chmod u+w "$HOME/.config/hypr/custom/late.lua"

        if ! grep -q 'require("custom.late")' "$HOME/.config/hypr/hyprland.lua" 2>/dev/null; then
          echo 'require("custom.late")' >> "$HOME/.config/hypr/hyprland.lua"
        fi
        sed -i 's/action = "move"/action = "workspace"/' "$HOME/.config/hypr/hyprland/general.lua"
        sed -i 's/direction = "swipe"/direction = "vertical"/' "$HOME/.config/hypr/hyprland/general.lua"
        sed -i '/-- Disable blur for every window/,+1d' "$HOME/.config/hypr/hyprland/rules.lua"
        sed -i 's|hyprctl setcursor [^ ]* [0-9]*|hyprctl setcursor pikachu-cursor 32|' "$HOME/.config/hypr/hyprland/execs.lua"
        if ! grep -q 'XCURSOR_THEME' "$HOME/.config/hypr/hyprland/env.lua" 2>/dev/null; then
          printf '\nhl.env("XCURSOR_THEME", "pikachu-cursor")\nhl.env("XCURSOR_SIZE", "32")\n' >> "$HOME/.config/hypr/hyprland/env.lua"
        fi
  '';

  # copyIllogicalImpulseConfigs wipes ~/.config/quickshell on every activation, so
  # restore end4-pC from the store each time. A writable copy (not a symlink) keeps
  # the old runtime behaviour; no network is needed since the source is prebuilt.
  home.activation.installEnd4pC = lib.hm.dag.entryAfter [ "copyIllogicalImpulseConfigs" ] ''
    END4_DIR="$HOME/.config/quickshell/end4-pC"
    $DRY_RUN_CMD rm -rf "$END4_DIR"
    $DRY_RUN_CMD mkdir -p "$(dirname "$END4_DIR")"
    $DRY_RUN_CMD cp -r ${end4pCPatched} "$END4_DIR"
    $DRY_RUN_CMD chmod -R u+w "$END4_DIR"
  '';

  # Install pre-built opencode v1.18.31 to ~/.local/bin/opencode (takes
  # precedence over the nix system path via PATH order). v1.18.30 has a
  # critical bug — TypeError in SystemPrompt.environment causes "Unexpected
  # server error" on every message. The nixpkgs source build has a
  # version-dependent node_modules hash that prevents simple overrideAttrs,
  # so we ship the upstream pre-built binary instead.
  #
  # The activation PATH is minimal (no tar/gzip), so the tools are pinned here.
  # The install runs in a subshell whose failure only warns: an offline boot or
  # a bad download must never abort the rest of the home-manager activation
  # (that leaves end-4's kitty.conf in place, which starts fish instead of zsh).
  home.activation.installOpenCode = lib.hm.dag.entryAfter [ "writeMyHyprKeybinds" ] ''
    OC_URL="https://github.com/anomalyco/opencode/releases/download/v1.18.31/opencode-linux-x64.tar.gz"
    OC_SHA256="e9312be75ed803b7415fc2aeabda1f4fe938912a39673762dc0c38c0e11ebde4"
    OC_BIN="$HOME/.local/bin/opencode"

    if ! [ "$("$OC_BIN" --version 2>/dev/null)" = "1.18.31" ]; then
      (
        set -e
        export PATH="${lib.makeBinPath [ pkgs.gnutar pkgs.gzip pkgs.coreutils pkgs.curl ]}:$PATH"
        mkdir -p "$HOME/.local/bin"
        tmp="$(mktemp -d)"
        trap 'rm -rf "$tmp"' EXIT
        curl -fsSL "$OC_URL" -o "$tmp/opencode.tar.gz"
        echo "$OC_SHA256  $tmp/opencode.tar.gz" | sha256sum -c -
        tar xzf "$tmp/opencode.tar.gz" -C "$tmp"
        install -m 755 "$tmp/opencode" "$OC_BIN"
      ) || echo "warning: opencode v1.18.31 install failed; skipping" >&2
    fi
  '';

  # freebuff is not packaged in nixpkgs; install it via npm into ~/.local
  # (npm's global prefix is ~/.local, set in ~/.npmrc, so it survives rebuilds).
  home.activation.installFreebuff = lib.hm.dag.entryAfter [ "installOpenCode" ] ''
    if ! command -v freebuff >/dev/null 2>&1 && ! [ -x "$HOME/.local/bin/freebuff" ]; then
      ${pkgs.nodejs-bin}/bin/npm install -g freebuff --prefix "$HOME/.local"
    fi
  '';

  # Boot the graphical-session.target at login. xdg-desktop-portal won't start
  # otherwise (Requisite=graphical-session.target), which breaks OBS screen
  # capture and app screen-share. graphical-session.target refuses manual
  # starts, so it has to be pulled as a dependency of a Wants= unit.
  systemd.user.services.boot-graphical-session = {
    Unit = {
      Description = "Activate the graphical session target (needed by xdg-desktop-portal)";
      Wants = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.coreutils}/bin/true";
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };

  systemd.user.services.audio-volume-boost = {
    Unit = {
      Description = "Boost built-in audio volume to 150%";
      After = [ "wireplumber.service" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${pkgs.bash}/bin/bash -c 'export PATH=/run/current-system/sw/bin:$PATH; for i in $(seq 1 30); do id=$(wpctl status | sed -n \"/Sinks:/,/Sources:/p\" | grep \"Built-in Audio Analog Stereo\" | grep -oE \"[0-9]+\" | head -1); if [ -n \"$id\" ]; then sleep 2; wpctl set-volume \"$id\" 1.5; exit 0; fi; sleep 1; done; exit 1'";
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };

  # Popup before each Google Calendar event. Put the calendar's "Secret address
  # in iCal format" in /etc/nixos/secrets/gcal-ics.url (gitignored), one per line.
  systemd.user.services.gcal-notify = {
    Unit.Description = "Announce upcoming Google Calendar events";
    Service = {
      Type = "oneshot";
      Environment = [
        "PATH=${lib.makeBinPath [ pkgs.libnotify ]}"
        "GCAL_LEAD_MINUTES=10"
      ];
      ExecStart = "${gcalNotifyPython}/bin/python ${./scripts/gcal-notify.py}";
    };
  };

  systemd.user.timers.gcal-notify = {
    Unit.Description = "Check for upcoming Google Calendar events every minute";
    Timer = {
      OnStartupSec = "30s";
      OnCalendar = "minutely";
      AccuracySec = "5s";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # fish is enabled by illogical-flake's dotfiles module; that makes
  # home-manager also manage ~/.config/fish/config.fish, which collides with
  # the illogical-flake copy and aborts the login-time home-manager
  # activation ("would be clobbered"), so overrides never apply after a
  # reboot. We use zsh, so disable it.
  programs.illogical-impulse = {
    enable = true;
    dotfiles.fish.enable = false;
  };

  programs.kitty = {
    enable = true;
    settings = {
      shell = "${pkgs.zsh}/bin/zsh";
      allow_remote_control = "yes";
      confirm_os_window_close = 0;
      cursor_shape = "beam";
      cursor_blink_interval = "0.5";
      cursor_trail = 3;
      cursor_trail_decay = "0.1 0.45";
      cursor_trail_start_threshold = 2;
      background_opacity = "0.75"; # lower = more transparent
      dynamic_background_opacity = "yes";
    };
    extraConfig = ''
      include ~/.local/state/quickshell/user/generated/terminal/kitty-theme.conf
    '';
  };

  xdg.configFile."kitty/kitty.conf".force = true;

  xdg.configFile."rofi/config.rasi" = {
    force = true;
    text = ''
      @theme "/home/cocofioren/.local/share/rofi/themes/rounded-green-dark.rasi"

      configuration {
        show-icons: true;
        icon-theme: "Papirus-Dark";
        drun-display-format: "{icon} {name}";
        display-drun: "Apps";
      }
    '';
  };

  home.file.".local/share/rofi/themes/rounded-green-dark.rasi" = {
    force = true;
    text = ''
      /* ROUNDED THEME FOR ROFI */
      /* Author: Newman Sanchez (https://github.com/newmanls) */

      * {
          bg0:    #212121A0;
          bg1:    #2A2A2A;
          bg2:    #3D3D3D80;
          bg3:    #4CAF50F2;
          fg0:    #E6E6E6;
          fg1:    #FFFFFF;
          fg2:    #969696;
          fg3:    #3D3D3D;
      }

      @import "template/rounded-template.rasi"
    '';
  };

  xdg.configFile."gtk-3.0/settings.ini".force = true;
  xdg.configFile."gtk-4.0/settings.ini".force = true;

  # gtk-3.0/gtk.css and gtk-4.0/gtk.css are generated by matugen (Material You
  # colours from the wallpaper) so Nautilus and every libadwaita app follow the
  # shell theme. Drop the old hardcoded sheet once and regenerate from the
  # current wallpaper; later wallpaper changes keep them in sync.
  home.activation.regenGtkMatugen = lib.hm.dag.entryAfter [ "copyIllogicalImpulseConfigs" ] ''
    GTK4_CSS="$HOME/.config/gtk-4.0/gtk.css"
    if [ -f "$GTK4_CSS" ] && grep -q "libadwaita named colors only" "$GTK4_CSS"; then
      $DRY_RUN_CMD rm -f "$GTK4_CSS"
    fi
    WP_FILE="$HOME/.local/state/quickshell/user/generated/wallpaper/path.txt"
    if [ ! -f "$GTK4_CSS" ] && [ -f "$WP_FILE" ] && [ -f "$(cat "$WP_FILE")" ]; then
      PATH="${lib.makeBinPath [ pkgs.matugen ]}:$PATH" $DRY_RUN_CMD matugen image "$(cat "$WP_FILE")" --mode dark --source-color-index 0 >/dev/null 2>&1 || true
    fi
  '';

  gtk = {
    enable = true;
    font = {
      name = "Google Sans Flex";
      size = 11;
    };
    gtk3 = {
      theme = {
        name = "adw-gtk3-dark";
        package = pkgs.adw-gtk3;
      };
      iconTheme = {
        name = "Papirus-Dark";
      };
      extraConfig = {
        gtk-application-prefer-dark-theme = 1;
      };
    };
    gtk4 = {
      iconTheme = {
        name = "Papirus-Dark";
      };
    };
  };

  xdg.configFile."qt6ct/qt6ct.conf" = {
    force = true;
    text = ''
      [Appearance]
      icon_theme=Papirus-Dark
      cursor_theme=pikachu-cursor
      cursor_size=32
    '';
  };

  home.file.".icons/pikachu-cursor" = {
    source = ./cursors/pikachu;
    recursive = true;
  };

  # Gradle cannot auto-detect JDKs in the nix store, so point toolchain lookup at gradleJdks
  home.file.".gradle/gradle.properties".text = ''
    org.gradle.java.installations.paths=${lib.concatMapStringsSep "," (jdk: "${jdk}/lib/openjdk") gradleJdks}
    org.gradle.java.installations.auto-download=false
  '';

  home.sessionVariables = {
    XCURSOR_THEME = "pikachu-cursor";
    XCURSOR_SIZE = "32";
    OPENCODE_DISABLE_AUTOUPDATE = "true";
    COPILOT_ALLOW_ALL = "true";
  };

  home.sessionPath = [
    "$HOME/.empryo/bin"
  ];

  programs.git = {
    enable = true;

    settings = {
      user.name = "colombefioren";
      user.email = "colomberakotonjanahary@gmail.com";

      init.defaultBranch = "main";
      pull.rebase = true;
      push.autoSetupRemote = true;
      fetch.prune = true;
      rerere.enabled = true;
    };
  };

  programs.fetch = {
    enable = true;
    labelColor = "cyan";
    speed = 1.0;
  };

  programs.spicetify =
    let
      spicePkgs = spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
    in
    {
      enable = true;
      theme = spicePkgs.themes.dribbblish // {
        additionalCss = ''
          /* ---- glassmorphism panels (mirror your kitty glass) ---- */
          .Root,
          .main-background,
          .main-container,
          .main-background-divider,
          .main-topBar-background,
          .now-playing-bar,
          .main-bar-column,
          .main-bar-content,
          .sidebar-container,
          .sidebar,
          .main-kva-window,
          .main-tabBar,
          .main-card,
          .main-cardMainActions,
          .main-actionable-item-grabArea,
          .main-listRow:hover,
          .main-listRow:active,
          .main-detailHeaderGradient,
          .page,
          .main-tile,
          .main-topBar-topbarViewport,
          .main-topBar-topbarContent,
          .main-topBar-topbarContentRight,
          .main-userWidget-box,
          .main-navBar,
          .main-navBarNav,
          .main-navLink,
          .main-globalNav-container,
          .main-albumArtCard,
          .main-albumArtCardDefault,
          .main-artistArtCard,
          .main-addButton,
          .main-nowPlayingBar,
          aside.main-alternativeModes,
          .lyrics-lyrics-background,
          .main-lyricsCinema-controls,
          #lyrics-backdrop,
          #lyrics-backdrop-container {
            background: rgba(18, 22, 28, 0.55) !important;
            backdrop-filter: blur(10px) saturate(120%) !important;
            -webkit-backdrop-filter: blur(10px) saturate(120%) !important;
          }
          /* ---- lyric backdrop: soft glass glow instead of flat black ---- */
          .lyrics-lyrics-background {
            background: radial-gradient(
                ellipse at 50% 18%,
                rgba(148, 151, 155, 0.28),
                rgba(148, 151, 155, 0.07) 52%,
                rgba(6, 7, 9, 0.6) 100%
              ) !important;
          }
          .lyrics-lyrics-background,
          .lyrics-lyrics-container {
            --lyrics-color-background: transparent !important;
          }
          .lyrics-lyrics-container {
            --lyrics-color-active: rgba(255, 255, 255, 0.96) !important;
            --lyrics-color-inactive: rgba(255, 255, 255, 0.42) !important;
            --lyrics-color-passed: rgba(255, 255, 255, 0.78) !important;
            --lyrics-color-messaging: rgba(255, 255, 255, 0.5) !important;
          }
          #lyrics-backdrop,
          #lyrics-backdrop-container {
            background: radial-gradient(
                ellipse at 50% 25%,
                rgba(148, 151, 155, 0.3),
                transparent 65%
              ), rgba(8, 9, 12, 0.5) !important;
            backdrop-filter: blur(40px) saturate(150%) !important;
            -webkit-backdrop-filter: blur(40px) saturate(150%) !important;
          }
          /* ---- card-like glass popups ---- */
          .main-topBar-topbarContentRight button:has(img),
          .main-userWidget-box[data-testid="user-widget-link"] {
            background: rgba(40, 52, 62, 0.85) !important;
            backdrop-filter: blur(12px) !important;
            -webkit-backdrop-filter: blur(12px) !important;
          }
          /* ---- unobtrusive dividers ---- */
          .main-background-divider {
            background: rgba(255, 255, 255, 0.06) !important;
          }
          .main-listRow-headerBackground {
            background: rgba(255, 255, 255, 0.03) !important;
          }
        '';
      };
      customColorScheme = {
        text = "E0E0E0";
        subtext = "ABABAB";
        main = "121216";
        sidebar = "1A1A1E";
        player = "17171B";
        card = "202024";
        shadow = "000000";
        selected-row = "3A3D42";
        button = "787C81";
        button-active = "989BA0";
        button-disabled = "464950";
        tab-active = "8C8F94";
        notification = "202024";
        notification-error = "C85A5A";
        misc = "D6D6D8";
        highlight = "C8CACC";
      };
      enabledExtensions = with spicePkgs.extensions; [
        adblock
        hidePodcasts
        fullAppDisplay
      ];
    };

  dconf = {
    enable = true;
    settings = {
      "org/gnome/desktop/interface" = {
        color-scheme = "prefer-dark";
        gtk-theme = "adw-gtk3-dark";
        accent-color = "gray";
        cursor-theme = "pikachu-cursor";
        cursor-size = 32;
      };
      "org/gnome/nautilus/preferences" = {
        click-policy = "single";
      };
    };
  };

  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    autocd = true;

    initContent = ''
      export PATH="$HOME/.local/bin:$PATH"

      # Local-only API key (kept in /etc/nixos/secrets, never committed). Read at
      # shell startup so changes apply without a rebuild, and so the raw value
      # never ends up in git.
      if [ -f /etc/nixos/secrets/freeinference.key ]; then
        export FREEINFERENCE_API_KEY="$(cat /etc/nixos/secrets/freeinference.key 2>/dev/null)"
      fi

      # typing a bare directory name (HACK, ..) cds there from anywhere, and tab
      # completes it case-insensitively (h<tab> -> HACK)
      cdpath=(. $HOME)
      zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'

      export NVM_DIR="$HOME/.nvm"
      [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
      [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

      for seq_file in ~/.cache/matugen/sequences ~/.cache/wal/sequences ~/.cache/wallust/sequences; do
        if [[ -f "$seq_file" ]]; then
          cat "$seq_file"
        fi
      done

      ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=8,bold"

      if command -v fetch >/dev/null 2>&1 && [ -t 1 ] && [ -n "$WAYLAND_DISPLAY" ]; then
        fetch
      fi
    '';

    shellAliases = {
      btw = "echo i use hyprland btw";
      ls = "eza --icons=auto";
      cat = "bat";
      nclean = "sudo nix-env -p /nix/var/nix/profiles/system --delete-generations old && sudo nix-collect-garbage -d && sudo nixos-rebuild switch --flake /etc/nixos#dellillah";
      startpos = "sudo systemctl start postgresql.target";
      stoppos = "sudo systemctl stop postgresql.service";
      nrs = "sudo nixos-rebuild switch --flake /etc/nixos#dellillah";
      nbuild = "sudo nixos-rebuild dry-build --flake /etc/nixos#dellillah";
      nupdate = "cd /etc/nixos && sudo nix flake update && sudo nixos-rebuild switch --flake /etc/nixos#dellillah && git add flake.lock && git commit -m 'chore: update flake.lock' && git push";
      empryo = "~/.empryo/bin/empryo";
      wvid = "$HOME/.config/quickshell/end4-pC/scripts/colors/switchwall.sh --mode dark $HOME/Downloads/wallpaper.mp4 >/dev/null 2>&1";
      wpic = "$HOME/.config/quickshell/end4-pC/scripts/colors/switchwall.sh --mode dark $HOME/Downloads/pokemon.png >/dev/null 2>&1";
    };

    profileExtra = ''
      if [ -z "$WAYLAND_DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
        exec start-hyprland
      fi
    '';
  };

  programs.starship = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  home.packages = with pkgs; [
    ripgrep
    fd
    bat
    eza
    btop
    yazi
    fish
    fishZshParity
    lazygit
    fastfetch
    fzf
    zoxide
    nautilus
    sushi # spacebar quick-look preview in Nautilus
    file-roller # archive integration in Nautilus
    ffmpegthumbnailer # video thumbnails
    webp-pixbuf-loader # webp thumbnails
    libheif # heic/heif thumbnails
    adw-gtk3
    cmatrix

    git
    gh
    git-lfs

    neovim
    tree-sitter
    gnumake
    cmake
    pkg-config
    unzip
    zip
    wget
    curl

    clang
    clang-tools
    lldb
    gdb
    ninja

    uv

    jetbrains.idea

    php84Symfony
    php84Symfony.packages.composer
    symfony-cli

    jdk21
    (maven.override { jdk_headless = jdk21; })
    gradle

    nodejs-bin
    typescript
    typescript-language-server
    bun

    go
    rustc
    cargo
    ruby
    perl

    alejandra
    nixfmt-rfc-style
    stylua
    shfmt
    shellcheck

    jq
    yq
    just
    direnv
    nix-direnv

    wl-clipboard
    cliphist
    wtype

    brave
    notion-electron
    vscode
    mpvpaper
    mpv
    vlc

    google-chrome
    firefox
    vivaldi
    zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default

    loupe
    evince
    celluloid
    obs-studio


    pavucontrol
    playerctl
    brightnessctl
    blueman

    adwaita-icon-theme
    hicolor-icon-theme
    papirus-icon-theme
  ];

  # Microsoft ships no Linux client for Copilot, so run the web app in its own Brave window
  xdg.desktopEntries.microsoft-copilot = {
    name = "Microsoft Copilot";
    genericName = "AI Assistant";
    exec = "brave --app=https://copilot.microsoft.com";
    icon = "brave-browser";
    categories = [ "Network" ];
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = [ "brave-browser.desktop" ];
      "x-scheme-handler/http" = [ "brave-browser.desktop" ];
      "x-scheme-handler/https" = [ "brave-browser.desktop" ];
      "x-scheme-handler/about" = [ "brave-browser.desktop" ];

      "image/jpeg" = [ "org.gnome.Loupe.desktop" ];
      "image/png" = [ "org.gnome.Loupe.desktop" ];
      "image/gif" = [ "org.gnome.Loupe.desktop" ];
      "image/webp" = [ "org.gnome.Loupe.desktop" ];
      "image/svg+xml" = [ "org.gnome.Loupe.desktop" ];

      "video/mp4" = [ "mpv.desktop" ];
      "video/x-matroska" = [ "mpv.desktop" ];
      "video/webm" = [ "mpv.desktop" ];
      "video/quicktime" = [ "mpv.desktop" ];

      "application/pdf" = [ "org.gnome.Evince.desktop" ];
    };
  };
  xdg.configFile."mimeapps.list".force = true;
  xdg.dataFile."applications/mimeapps.list".force = true;
}
