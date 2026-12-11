# RavenShield Dedicated Server

This Docker container sets up an environment to host the RavenShield Dedicated Server using Ubuntu, Wine, and Xvfb.

## Overview
- Mount a volume at `/rvs`. On first start the container downloads the dedicated server files and patches from the Internet Archive into `/rvs/setup/game`, extracts them to `/rvs/gamefiles`, and installs OpenRVS. Set `BYO_GAMEFILES=true` to supply your own files in `/rvs/gamefiles` instead (the root of the game: `system`, `mods`, `maps` ...).
- Forward the game port and the server beacon port (`PORT` and `PORT+1000`, UDP; default `7777` and `8777`). `PORT+2000` is only used for LAN discovery.
- OpenRVS replaces the defunct Ubisoft server list. The server only registers with the OpenRVS list when OpenRVS reports it is up to date, so keep `OPENRVS_VERSION` current.

## Setup and OpenRVS
| Variable | Description | Default |
|----------|-------------|---------|
| `INSTALL_OPENRVS` | Download and install OpenRVS | `true` |
| `OPENRVS_VERSION` | OpenRVS release to install (from github.com/OpenRVS-devs/OpenRVS). A cached zip of a different version is replaced automatically. | `v1.9` |
| `OPENRVS_URL` | Override the OpenRVS zip download URL | release URL for `OPENRVS_VERSION` |
| `OPENRVS_KEEP_LOCAL_ZIP` | Use your own `/rvs/setup/openrvs/openrvs.zip` without checking the version | `false` |
| `OPENRVS_DEBUG` | Use the `-Debug` builds from the OpenRVS zip if present | `false` |
| `OPENRVS_MANUAL_REGISTRATION` | Register `PUBLIC_IP:PORT` with openrvs.org once OpenRVS reports "up to date", then re-check every `OPENRVS_REGISTRATION_INTERVAL` | `false` |
| `OPENRVS_REGISTRATION_INTERVAL` | Seconds between registration checks (re-registers only when the public IP changes) | `3600` |
| `OPENRVS_UPTODATE_PATTERN` | Log line (wildcards allowed) that triggers registration | `*OpenRVS is up to date*` |
| `OPENRVS_SERVER_INFO_INTERVAL` | Seconds between printing server info from the OpenRVS beacon | `300` |
| `PUBLIC_IP` | Public IP to register; looked up via api.ipify.org when empty | ` ` |
| `PATCH_R6GAMESERVICE` | Apply the built-in hex patch to `system/R6GameService.dll` on start (idempotent) | `true` |
| `BYO_GAMEFILES` | Skip downloading server files; use what is in `/rvs/gamefiles` | `false` |
| `FORCE_INITIALISE` | Delete everything in `/rvs` and start fresh | `false` |
| `FORCE_INITIALISE_GAMEFILES` | Delete `/rvs/gamefiles` and re-extract | `false` |
| `FORCE_INITIALISE_SETUP` | Delete `/rvs/setup` (downloads) and download again | `false` |
| `INI_CFG` / `SERVER_CFG` | Names of the engine and server ini files in `system/` | `RavenShield.ini` / `Server.ini` |
| `MOD` | Run an expansion/mod, e.g. `AthenaSword` or `IronWrath` (see below) | ` ` (Raven Shield) |

## Running Athena Sword / Iron Wrath (or another mod)
The dedicated server files do not include expansion content; copy it from your own game install.

1. Put the mod's `.mod` file in `/rvs/gamefiles/mods/` (e.g. `mods/AthenaSword.mod`) and its content folder next to it (`mods/AthenaSword/`). The content folder can be a shared read-only bind mount.
2. Set `MOD=AthenaSword`. The server then starts with `UCC.exe server -mod=AthenaSword`, sets `[Core.System] CurrentMod`, and patches OpenRVS into `mods/AthenaSword.mod`.
3. With a mod active the game reads the **mod's own server ini** (from `m_szIniFilesDir`/`m_szServerIni` in the `.mod`, e.g. `mods/AthenaSword/System/ServerAthenaSword.ini`), so presets, `MAP_n`/`GAMETYPE_n` and `SERVER_SETTING_*` are written there. If the content folder is read-only, bind-mount a writable copy of that one file over it.
4. Expansion game types are accepted in `GAMETYPE_n`, e.g. `ASGame.R6CaptureTheEnemyAdvGame`, `ASGame.R6KamikazeGame`.

```sh
docker run -e MOD=AthenaSword -e GAME_PRESET=ADVERSARIAL -e PORT=7784 \
  -v rvs-as:/rvs -v /games/RS3/Mods/AthenaSword:/rvs/gamefiles/mods/AthenaSword:ro \
  -v ./ServerAthenaSword.ini:/rvs/gamefiles/mods/AthenaSword/System/ServerAthenaSword.ini \
  -p 7784:7784/udp -p 8784:8784/udp ghcr.io/danpowell88/ravenshield_dedicatedserver
```
(copy `AthenaSword.mod` into the `rvs-as` volume's `gamefiles/mods/` first)

# Environment Variables

## Game Presets
You can use the `GAME_PRESET` variable to quickly configure common server settings:

| Preset | Description |
|--------|-------------|
| `ADVERSARIAL` | PVP preset with competitive settings |
| `COOP` | PVE preset optimized for cooperative play |

## Server Configuration
The following environment variables can be used to configure the server these will override any settings applied via the game preset:

| Variable | Description | Section | Key | Default |
|----------|-------------|---------|-----|---------|
| `PORT` | Base port for server (automatically sets beacon ports) | URL | Port | `7777` |
| `NAME` | Name of the server | Engine.R6ServerInfo | ServerName | `Raven Shield ADVER` |
| `MOTD` | Message of the day | Engine.R6ServerInfo | MOTD | ` ` |
| `MAX_PLAYERS` | Maximum number of players | Engine.R6ServerInfo | MaxPlayers | `16` |
| `ROUND_TIME` | Time limit per round (seconds) | Engine.R6ServerInfo | RoundTime | `240` |
| `BETWEEN_ROUND_TIME` | Time between rounds (seconds) | Engine.R6ServerInfo | BetweenRoundTime | `45` |
| `ROUNDS_PER_MATCH` | Number of rounds per match | Engine.R6ServerInfo | RoundsPerMatch | `10` |
| `ROTATE_MAP` | Enable/disable map rotation | Engine.R6ServerInfo | RotateMap | `True` |
| `GAME_PASSWORD` | Password to join the server | Engine.R6ServerInfo | GamePassword | ` ` |
| `ADMIN_PASSWORD` | Admin password | Engine.R6ServerInfo | AdminPassword | ` ` |
| `USE_ADMIN_PASSWORD` | Enable admin password (set to True if ADMIN_PASSWORD is set) | Engine.R6ServerInfo | UseAdminPassword | `False` |
| `FRIENDLY_FIRE` | Enable/disable friendly fire | Engine.R6ServerInfo | FriendlyFire | `True` |
| `FORCE_FIRST_PERSON` | Force first person view | Engine.R6ServerInfo | ForceFPersonWeapon | `True` |
| `CAM_FIRST_PERSON` | Allow first person camera | Engine.R6ServerInfo | CamFirstPerson | `True` |
| `CAM_THIRD_PERSON` | Allow third person camera | Engine.R6ServerInfo | CamThirdPerson | `True` |
| `CAM_FREE_THIRD_P` | Allow free third person camera | Engine.R6ServerInfo | CamFreeThirdP | `True` |
| `CAM_GHOST` | Allow ghost camera | Engine.R6ServerInfo | CamGhost | `True` |
| `CAM_FADE_TO_BLACK` | Enable fade to black on death | Engine.R6ServerInfo | CamFadeToBlack | `False` |
| `CAM_TEAM_ONLY` | Restrict camera to team only | Engine.R6ServerInfo | CamTeamOnly | `True` |
| `NUM_TERRORISTS` | Number of terrorists (PVE mode) | Engine.R6ServerInfo | NbTerro | `0` |
| `DIFFICULTY_LEVEL` | AI difficulty level (1-3) | Engine.R6ServerInfo | DiffLevel | `2` |
| `AI_BACKUP` | Enable/disable AI backup | Engine.R6ServerInfo | AIBkp | `False` |
| `BOMB_TIME` | Time limit for bomb defusal (seconds) | Engine.R6ServerInfo | BombTime | `45` |
| `ALLOW_ARM_PATCH` | Allow custom arm patches | Engine.R6ServerInfo | AllowArmPatch | `True` |
| `LOUD_FOOT` | Enable loud footsteps | Engine.R6ServerInfo | LoudFoot | `True` |
| `SHOW_NAMES` | Show player names | Engine.R6ServerInfo | ShowNames | `True` |
| `INTERNET_SERVER` | Mark as internet server | Engine.R6ServerInfo | InternetServer | `True` |
| `AUTOBALANCE` | Enable team autobalance | Engine.R6ServerInfo | Autobalance | `True` |
| `TEAM_KILLER_PENALTY` | Enable team killer penalties | Engine.R6ServerInfo | TeamKillerPenalty | `True` |
| `ALLOW_RADAR` | Enable radar | Engine.R6ServerInfo | AllowRadar | `True` |
| `DEDICATED_SERVER` | Mark as dedicated server | Engine.R6ServerInfo | DedicatedServer | `True` |
| `SPAM_THRESHOLD` | Chat spam threshold | Engine.R6ServerInfo | SpamThreshold | `4` |
| `CHAT_LOCK_DURATION` | Chat lock duration (seconds) | Engine.R6ServerInfo | ChatLockDuration | `30` |
| `VOTE_BROADCAST_MAX_FREQUENCY` | Vote broadcast frequency | Engine.R6ServerInfo | VoteBroadcastMaxFrequency | `30` |

## Port Configuration
When setting the `PORT` variable, the following ports are automatically configured:
- Game Port: `PORT` (default: 7777)
- Server Beacon Port: `PORT + 1000` (default: 8777)
- Beacon Port: `PORT + 2000` (default: 9777)

## Map Configuration
You can configure up to 32 maps (0-31) using these environment variables:

| Variable | Description | Default |
|----------|-------------|---------|
| `MAP_n` | Map name for slot n (0-31) | None |
| `GAMETYPE_n` | Game type for map n (0-31) | `R6Game.R6TeamDeathMatchGame` |

Valid game types are:
- `R6Game.R6TeamBomb` (PVP - Team Bomb Mission)
- `R6Game.R6HostageRescueAdvGame` (PVP - Hostage Rescue)
- `R6Game.R6TeamDeathMatchGame` (PVP - Team Deathmatch)
- `R6Game.R6EscortPilotGame` (PVP - Pilot Escort)
- `R6Game.R6DeathMatch` (PVP - Free for All)
- `R6Game.R6TerroristHuntCoopGame` (PVE - Terrorist Hunt)

Example:
```sh
MAP_0=Training_MP
GAMETYPE_0=R6Game.R6TeamDeathMatchGame
MAP_1=Airport_MP
GAMETYPE_1=R6Game.R6TerroristHuntCoopGame
```

## Advanced Configuration
Additional configuration options can be set using, this overrides all other values set by other environment variable means:
- `SERVER_SETTING_*` prefix for Server.ini values
- `RAVENSHIELD_SETTING_*` prefix for RavenShield.ini values
- `OPENRVS_SETTING_*` prefix for openrvs.ini values

The format is `PREFIX_SECTION__KEY=VALUE` (note double underscore for section separation)

ie. `SERVER_SETTING_Engine__R6ServerInfo_ServerName=MyServer` or `SERVER_SETTING_Engine__R6ServerInfo_ServerBehindNAT=True`

# Usage
Example command to run the server

```sh 
docker run -p:7777:7777/udp -p:8777:8777/udp -p:9777:9777/udp ghcr.io/danpowell88/ravenshield_dedicatedserver
```

Use a different port
```sh
docker run -e PORT=5555 -p:5555:5555/udp -p:6555:6555/udp -p:7555:7555/udp ghcr.io/danpowell88/ravenshield_dedicatedserver
```

Run a coop server
```sh
docker run -e GAME_PRESET=COOP -p:7777:7777/udp -p:8777:8777/udp -p:9777:9777/udp ghcr.io/danpowell88/ravenshield_dedicatedserver
```

Run an adversarial server
```sh
docker run -e GAME_PRESET=ADVERSARIAL -p:7777:7777/udp -p:8777:8777/udp -p:9777:9777/udp ghcr.io/danpowell88/ravenshield_dedicatedserver
```

Run an internet server that registers itself with the OpenRVS server list
```sh
docker run -v rvs:/rvs -e GAME_PRESET=COOP -e INTERNET_SERVER=true -e OPENRVS_MANUAL_REGISTRATION=true \
  -e SERVER_SETTING_Engine__R6ServerInfo_ServerBehindNAT=True \
  -p:7777:7777/udp -p:8777:8777/udp ghcr.io/danpowell88/ravenshield_dedicatedserver
```

# Future Enhancements
Add a health check based on the OpenRVS beacon