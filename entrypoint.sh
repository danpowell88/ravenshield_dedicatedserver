#!/bin/bash

set -e
# Write ini files in place: crudini's default (temp file + rename) fails when the file is a bind mount
# inside a read-only folder, e.g. a writable copy of a mod's server ini over a read-only mod folder.
crudini() {
    case "$1" in
        --set|--del) local op="$1"; shift; command crudini "$op" --inplace "$@" ;;
        *) command crudini "$@" ;;
    esac
}


GAMEFILES_DIR="/rvs/gamefiles"
SETUP_DIR="/rvs/setup"

mkdir -p "$SETUP_DIR"
mkdir -p "$GAMEFILES_DIR"

if [[ "${FORCE_INITIALISE,,}" == "true" ]]; then
    rm -rf /rvs/*
    rm -rf /rvs/.[!.]*
    rm -rf /rvs/..?*
fi

if [[ "${FORCE_INITIALISE_GAMEFILES,,}" == "true" ]]; then
    echo "Force initialisation is enabled, removing all files in $GAMEFILES_DIR directory."
    rm -rf $GAMEFILES_DIR
fi

if [[ "${FORCE_INITIALISE_SETUP,,}" == "true" ]]; then
    echo "Force initialisation is enabled, removing all files in $SETUP_DIR directory."
    rm -rf $SETUP_DIR
fi

if [[ "${BYO_GAMEFILES,,}" == "true" ]]; then
    echo "BYO_GAMEFILES is true, skipping download and extraction of server files."
else
    # Skip download_server_files if $SETUP_DIR is not empty, allows providing own source for game files
    # and redownloading server files if they already exist
    if [ "$(ls -A "$SETUP_DIR/game" 2>/dev/null)" ]; then
        echo "Setup games files directory is not empty, skipping downloading server files."    
    else
        echo "Downloading server files..."
        ZIP_URL="https://archive.org/download/ravenshield-windows-dedicated-server-files-and-patches/Ravenshield%20Windows%20Dedicated%20Server%20Files%20and%20Patches.zip"
        mkdir -p $SETUP_DIR/game
        curl -L -o "$SETUP_DIR/game/dedicated_server_files.zip" "$ZIP_URL"
    fi

    # OpenRVS: download the requested version (OPENRVS_VERSION) unless the cached zip already matches.
    # The server only registers with the OpenRVS list when OpenRVS reports "up to date", so an old cached
    # zip (e.g. v1.6 from earlier images) is replaced automatically. Set OPENRVS_KEEP_LOCAL_ZIP=true to use
    # your own $SETUP_DIR/openrvs/openrvs.zip as-is.
    OPENRVS_VERSION="${OPENRVS_VERSION:-v1.9}"
    OPENRVS_URL="${OPENRVS_URL:-https://github.com/OpenRVS-devs/OpenRVS/releases/download/${OPENRVS_VERSION}/OpenRVS-${OPENRVS_VERSION}.zip}"
    OPENRVS_VERSION_FILE="$SETUP_DIR/openrvs/version.txt"
    if [[ "${INSTALL_OPENRVS,,}" != "true" ]]; then
        echo "Skipping OpenRVS download as INSTALL_OPENRVS is not set to true."
    elif [[ "${OPENRVS_KEEP_LOCAL_ZIP,,}" == "true" && -f "$SETUP_DIR/openrvs/openrvs.zip" ]]; then
        echo "OPENRVS_KEEP_LOCAL_ZIP is true, using existing $SETUP_DIR/openrvs/openrvs.zip."
    elif [ -f "$SETUP_DIR/openrvs/openrvs.zip" ] && [ "$(cat "$OPENRVS_VERSION_FILE" 2>/dev/null)" == "$OPENRVS_VERSION" ]; then
        echo "OpenRVS $OPENRVS_VERSION already downloaded."
    else
        echo "Downloading OpenRVS $OPENRVS_VERSION from $OPENRVS_URL ..."
        mkdir -p "$SETUP_DIR/openrvs"
        if curl -fL -o "$SETUP_DIR/openrvs/openrvs.zip.part" "$OPENRVS_URL"; then
            [ -f "$SETUP_DIR/openrvs/openrvs.zip" ] && mv -f "$SETUP_DIR/openrvs/openrvs.zip" "$SETUP_DIR/openrvs/openrvs.zip.previous"
            mv -f "$SETUP_DIR/openrvs/openrvs.zip.part" "$SETUP_DIR/openrvs/openrvs.zip"
            echo "$OPENRVS_VERSION" > "$OPENRVS_VERSION_FILE"
        else
            rm -f "$SETUP_DIR/openrvs/openrvs.zip.part"
            if [ -f "$SETUP_DIR/openrvs/openrvs.zip" ]; then
                echo "WARNING: OpenRVS download failed, keeping the existing openrvs.zip."
            else
                echo "ERROR: OpenRVS download failed and no openrvs.zip is available."
                exit 1
            fi
        fi
    fi

    echo "Check to Extracting server files..."
    if [ ! "$(ls -A "$GAMEFILES_DIR" 2>/dev/null)" ]; then
        echo "Extracting server files..."
        unzip -o "$SETUP_DIR/game/dedicated_server_files.zip" -d "$SETUP_DIR/extracted_files"

        find "$SETUP_DIR/extracted_files" -type f -name '*.zip' | while read zipfile; do
            dir=$(dirname "$zipfile")
            base=$(basename "$zipfile" .zip)
            # Remove 'win32' (case-insensitive) from the filename before extracting numbers
            nums=$(echo "$base" | sed 's/[Ww][Ii][Nn]32//g' | grep -o '[0-9]\+' | tr -d '\n')
            if [ -n "$nums" ]; then
                newname="$dir/$nums.zip"
                if [ "$zipfile" != "$newname" ]; then
                    mv "$zipfile" "$newname"
                fi
            fi
        done

        # Directories to look for (case-insensitive)
        DIRS="Animations ArmPatches KarmaData Maps Mods Save Sounds StaticMeshes System Template Textures"

        # Process each internal zip file one after the other, alphabetically
        find "$SETUP_DIR/extracted_files" -type f -name '*.zip' | sort | while read innerzip; do
            # Create a directory named after the zip file (without .zip)
            innerdir="${innerzip%.zip}"
            mkdir -p "$innerdir"
            unzip -o "$innerzip" -d "$innerdir"

            # After each unzip, check for the highest directory containing any required dirs
            HIGHEST_DIR=""
            while IFS= read -r dir; do
                for d in $DIRS; do
                    if [ -d "$dir/$d" ] || [ -d "$dir/$(echo $d | tr '[:upper:]' '[:lower:]')" ]; then
                        HIGHEST_DIR="$dir"
                        break 2
                    fi
                done            
            done < <(find "$innerdir" -type d -print | sort)

            if [ ! -z "$HIGHEST_DIR" ]; then
                cd "$HIGHEST_DIR"
                # Rename all immediate subdirectories to lowercase, but only if the case is different
                for d in */; do
                    d="${d%/}"
                    lower=$(echo "$d" | tr '[:upper:]' '[:lower:]')
                    if [ "$d" != "$lower" ]; then
                        # use a temporary folder in case the volume mount is a windows share
                        # and the rename fails due to case insensitivity
                        echo "Renaming $d to $lower"
                        tmp="${d}_tmp_mv"
                        mv "$d" "$tmp"
                        mv "$tmp" "$lower"
                    fi
                done

                # copy pwd to $GAMEFILES_DIR
                echo "Copying files from $HIGHEST_DIR to $GAMEFILES_DIR" 
                cp -a . "$GAMEFILES_DIR/"
            else
                echo "No required directories found in $innerzip"
                exit 1
            fi
        done
        
        rm -rf $SETUP_DIR/extracted_files
    fi 
fi   

if [[ "${PATCH_R6GAMESERVICE,,}" == "true" ]]; then
    echo "Patching R6GameService.dll hex values"
    cd $GAMEFILES_DIR/system 
    xxd -p R6GameService.dll > R6GameService.hex 
    sed -i 's/dfe0f6c44175/dfe0f6c441eb/g' R6GameService.hex 
    xxd -p -r R6GameService.hex > R6GameService.dll 
    rm R6GameService.hex  
fi   

# Patch OpenRVS if BYO_GAMEFILES is false or INSTALL_OPENRVS is true
if [[ "${BYO_GAMEFILES,,}" != "true" || "${INSTALL_OPENRVS,,}" == "true" ]]; then
    echo "Patching OpenRVS"
    mkdir -p $SETUP_DIR/extracted_files/openrvs
    unzip -o "$SETUP_DIR/openrvs/openrvs.zip" -d "$SETUP_DIR/extracted_files/openrvs"

    # If OPENRVS_DEBUG is true, use debug files and rename them
    if [[ "${OPENRVS_DEBUG,,}" == "true" ]]; then
        echo "Using OpenRVS debug binaries"
        if [ -f "$SETUP_DIR/extracted_files/openrvs/OpenRVS-Debug.u" ]; then
            mv -f "$SETUP_DIR/extracted_files/openrvs/OpenRVS-Debug.u" "$SETUP_DIR/extracted_files/openrvs/OpenRVS.u"
        fi
        for ext in utx u; do
            if [ -f "$SETUP_DIR/extracted_files/openrvs/OpenRenderFix-Debug.$ext" ]; then
                mv -f "$SETUP_DIR/extracted_files/openrvs/OpenRenderFix-Debug.$ext" "$SETUP_DIR/extracted_files/openrvs/OpenRenderFix.$ext"
            fi
        done
    fi

    for f in openrvs.ini OpenRVS.u R6ClassDefines.ini Servers.list; do
        if [ -f "$SETUP_DIR/extracted_files/openrvs/$f" ]; then
            cp -f "$SETUP_DIR/extracted_files/openrvs/$f" "$GAMEFILES_DIR/system/"
        else
            echo "WARNING: OpenRVS package has no $f"
        fi
    done

    # OpenRenderFix shipped as a texture package (OpenRenderFix.utx) up to v1.6 and as a code package
    # (OpenRenderFix.u, belongs in system/) from v1.7. Install whichever the zip contains and remove the
    # other, so the engine does not find two packages with the same name.
    if [ -f "$SETUP_DIR/extracted_files/openrvs/OpenRenderFix.u" ]; then
        cp -f "$SETUP_DIR/extracted_files/openrvs/OpenRenderFix.u" "$GAMEFILES_DIR/system/OpenRenderFix.u"
        rm -f "$GAMEFILES_DIR/textures/OpenRenderFix.utx"
    elif [ -f "$SETUP_DIR/extracted_files/openrvs/OpenRenderFix.utx" ]; then
        cp -f "$SETUP_DIR/extracted_files/openrvs/OpenRenderFix.utx" "$GAMEFILES_DIR/textures/OpenRenderFix.utx"
        rm -f "$GAMEFILES_DIR/system/OpenRenderFix.u"
    else
        echo "WARNING: OpenRVS package has no OpenRenderFix package"
    fi

    echo "Patching OpenRVS configuration"
    # Add OpenRVS configuration to Ravenshield.mod
    # Patch the .mod file of the mod the server runs (MOD, e.g. AthenaSword or IronWrath; default RavenShield)
    MOD_FILE="$GAMEFILES_DIR/mods/${MOD:-RavenShield}.mod"
    if [ ! -f "$MOD_FILE" ]; then
        echo "ERROR: $MOD_FILE not found. Put the mod's .mod file and content folder in $GAMEFILES_DIR/mods/ (MOD=${MOD:-RavenShield})."
        exit 1
    fi
    sed -i '/ServerActors=IpDrv.UdpBeacon/d' "$MOD_FILE"
    grep -q "ServerActors=OpenRVS.OpenServer" "$MOD_FILE" || echo "ServerActors=OpenRVS.OpenServer" >> "$MOD_FILE"
    grep -q "ServerActors=OpenRVS.OpenBeacon" "$MOD_FILE" || echo "ServerActors=OpenRVS.OpenBeacon" >> "$MOD_FILE"
    grep -q "ServerActors=OpenRenderFix.OpenFix" "$MOD_FILE" || echo "ServerActors=OpenRenderFix.OpenFix" >> "$MOD_FILE"
    grep -q "ServerPackages=OpenRenderFix" "$MOD_FILE" || echo "ServerPackages=OpenRenderFix" >> "$MOD_FILE"

    rm -rf "$SETUP_DIR/extracted_files"
fi

# Function to validate game type
validate_gametype() {
    local gt=$1
    # Base game types (R6Game.*) plus expansion game types (ASGame.* Athena Sword, IWGame.* Iron Wrath, any mod package).
    if [[ "$gt" =~ ^[A-Za-z0-9_]+\.R6[A-Za-z0-9_]+$ ]]; then
        return 0
    fi
    echo "WARNING: Invalid game type '$gt'. Expected Package.Class, e.g.:"
    echo "- R6Game.R6TeamBomb, R6Game.R6HostageRescueAdvGame, R6Game.R6TeamDeathMatchGame"
    echo "- R6Game.R6EscortPilotGame, R6Game.R6DeathMatch, R6Game.R6TerroristHuntCoopGame"
    echo "- ASGame.R6CaptureTheEnemyAdvGame, ASGame.R6KamikazeGame (Athena Sword)"
    return 1
}

# Server settings file the game actually reads: system/$SERVER_CFG, or with a mod (MOD=AthenaSword...) the mod's own
# server ini (m_szIniFilesDir/m_szServerIni in mods/$MOD.mod, e.g. Mods/AthenaSword/System/ServerAthenaSword.ini).
SERVER_INI_FILE="$GAMEFILES_DIR/system/$SERVER_CFG"
if [ -n "$MOD" ]; then
    MOD_DEF="$GAMEFILES_DIR/mods/$MOD.mod"
    MOD_INI_DIR=$(grep -i -m1 "^m_szIniFilesDir=" "$MOD_DEF" 2>/dev/null | cut -d= -f2- | tr -d '\r' | tr '\\' '/')
    MOD_SRV_INI=$(grep -i -m1 "^m_szServerIni=" "$MOD_DEF" 2>/dev/null | cut -d= -f2- | tr -d '\r')
    if [ -n "$MOD_INI_DIR" ] && [ -n "$MOD_SRV_INI" ]; then
        found=$(find "$GAMEFILES_DIR" -ipath "$GAMEFILES_DIR/$MOD_INI_DIR/$MOD_SRV_INI.ini" 2>/dev/null | head -1)
        if [ -n "$found" ]; then
            SERVER_INI_FILE="$found"
        else
            echo "WARNING: $MOD server ini $MOD_INI_DIR/$MOD_SRV_INI.ini not found, using $SERVER_INI_FILE"
        fi
    fi
    echo "Server settings file: $SERVER_INI_FILE"
    if [ ! -w "$SERVER_INI_FILE" ]; then
        echo "ERROR: $SERVER_INI_FILE is not writable (mount a writable copy of it if the mod folder is read-only)."
        exit 1
    fi
fi

# If INTERNET_SERVER is not set, read it from the server config INI
if [ -z "$INTERNET_SERVER" ]; then
    INTERNET_SERVER=$(crudini --get "$SERVER_INI_FILE" "Engine.R6ServerInfo" "InternetServer" 2>/dev/null || echo "")
fi

# Set base ports, these are calculated due to OpenRVS requirements
if [ -z "$PORT" ]; then
    # Read port from INI file if not set in environment
    PORT=$(crudini --get "$GAMEFILES_DIR/system/$INI_CFG" "URL" "Port")
fi

if [ ! -z "$PORT" ]; then
    SERVER_BEACON_PORT=$((PORT + 1000))
    BEACON_PORT=$((PORT + 2000))

    # Set port configurations
    crudini --set "$GAMEFILES_DIR/system/$INI_CFG" "URL" "Port" "$PORT"
    crudini --set "$GAMEFILES_DIR/system/$INI_CFG" "IpDrv.UdpBeacon" "ServerBeaconPort" "$SERVER_BEACON_PORT"
    crudini --set "$GAMEFILES_DIR/system/$INI_CFG" "IpDrv.UdpBeacon" "BeaconPort" "$BEACON_PORT"
fi

if [ ! -z "$GAME_PRESET" ]; then
    case "$GAME_PRESET" in
        "ADVERSARIAL")
            echo "Setting up server for adversarial mode"
            # Set adversarial preset values
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "MaxPlayers" "16"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "NbTerro" "0"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundTime" "240"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BetweenRoundTime" "45"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BombTime" "45"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFirstPerson" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamThirdPerson" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFreeThirdP" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamGhost" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFadeToBlack" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamTeamOnly" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "FriendlyFire" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "Autobalance" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "TeamKillerPenalty" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AllowRadar" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundsPerMatch" "10"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ForceFPersonWeapon" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "Raven Shield ADVER"

            declare -A maps=([0]="Airport" [1]="Alpines" [2]="Bank" [3]="Garage" [4]="Import_Export" 
                           [5]="Island_Dawn" [6]="MeatPacking" [7]="Mountain_High" [8]="Oil_Refinery"
                           [9]="Parade" [10]="Peaks" [11]="Penthouse" [12]="Presidio" [13]="Prison"
                           [14]="Shipyard" [15]="Streets" [16]="Training" [17]="Warehouse")

            declare -A gametypes=([0]="R6Game.R6TeamBomb" [1]="R6Game.R6HostageRescueAdvGame" 
                                [2]="R6Game.R6TeamBomb" [3]="R6Game.R6TeamDeathMatchGame"
                                [4]="R6Game.R6EscortPilotGame" [5]="R6Game.R6DeathMatch"
                                [6]="R6Game.R6TeamBomb" [7]="R6Game.R6EscortPilotGame"
                                [8]="R6Game.R6HostageRescueAdvGame" [9]="R6Game.R6TeamBomb"
                                [10]="R6Game.R6TeamDeathMatchGame" [11]="R6Game.R6TeamDeathMatchGame"
                                [12]="R6Game.R6DeathMatch" [13]="R6Game.R6TeamBomb"
                                [14]="R6Game.R6TeamBomb" [15]="R6Game.R6TeamDeathMatchGame"
                                [16]="R6Game.R6DeathMatch" [17]="R6Game.R6EscortPilotGame")

            for i in {0..31}; do
                if [ ! -z "${maps[$i]}" ]; then
                    crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "Maps[$i]" "${maps[$i]}"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "GameType[$i]" "${gametypes[$i]}"
                fi
            done
            ;;
        "COOP")
            echo "Setting up server for cooperative mode"
            # Set cooperative preset values
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "MaxPlayers" "8"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "NbTerro" "20"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundTime" "600"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BetweenRoundTime" "30"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BombTime" "300"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFirstPerson" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamThirdPerson" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFreeThirdP" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamGhost" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFadeToBlack" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamTeamOnly" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "FriendlyFire" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "Autobalance" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "TeamKillerPenalty" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AllowRadar" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundsPerMatch" "1"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ForceFPersonWeapon" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AIBkp" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "DiffLevel" "2"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "Raven Shield COOP"

            declare -A maps=([0]="Airport" [1]="Alpines" [2]="Bank" [3]="Garage" [4]="Import_Export" 
                           [5]="Island_Dawn" [6]="MeatPacking" [7]="Mountain_High" [8]="Oil_Refinery"
                           [9]="Parade" [10]="Peaks" [11]="Penthouse" [12]="Presidio" [13]="Prison"
                           [14]="Shipyard" [15]="Streets" [16]="Training" [17]="Warehouse")

            declare -A gametypes=([0]="R6Game.R6TerroristHuntCoopGame" [1]="R6Game.R6TerroristHuntCoopGame" 
                                [2]="R6Game.R6TerroristHuntCoopGame" [3]="R6Game.R6TerroristHuntCoopGame"
                                [4]="R6Game.R6TerroristHuntCoopGame" [5]="R6Game.R6TerroristHuntCoopGame"
                                [6]="R6Game.R6TerroristHuntCoopGame" [7]="R6Game.R6TerroristHuntCoopGame"
                                [8]="R6Game.R6TerroristHuntCoopGame" [9]="R6Game.R6TerroristHuntCoopGame"
                                [10]="R6Game.R6TerroristHuntCoopGame" [11]="R6Game.R6TerroristHuntCoopGame"
                                [12]="R6Game.R6TerroristHuntCoopGame" [13]="R6Game.R6TerroristHuntCoopGame"
                                [14]="R6Game.R6TerroristHuntCoopGame" [15]="R6Game.R6TerroristHuntCoopGame"
                                [16]="R6Game.R6TerroristHuntCoopGame" [17]="R6Game.R6TerroristHuntCoopGame")

            for i in {0..31}; do
                if [ ! -z "${maps[$i]}" ]; then
                    crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "Maps[$i]" "${maps[$i]}"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "GameType[$i]" "${gametypes[$i]}" 
                fi                               
            done
            ;;
        "DEATHMATCH"|"TEAMDEATHMATCH"|"BOMB"|"HOSTAGERESCUE"|"ESCORTPILOT")
            # Use adversarial settings for all these presets, just change gametype and server name
            case "$GAME_PRESET" in
                "DEATHMATCH")
                    echo "Setting up server for deathmatch mode"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "Raven Shield DM"
                    gametype="R6Game.R6DeathMatch"
                    ;;
                "TEAMDEATHMATCH")
                    echo "Setting up server for team deathmatch mode"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "Raven Shield TDM"
                    gametype="R6Game.R6TeamDeathMatchGame"
                    ;;
                "BOMB")
                    echo "Setting up server for bomb mode"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "Raven Shield BOMB"
                    gametype="R6Game.R6TeamBomb"
                    ;;
                "HOSTAGERESCUE")
                    echo "Setting up server for hostage rescue mode"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "Raven Shield HR"
                    gametype="R6Game.R6HostageRescueAdvGame"
                    ;;
                "ESCORTPILOT")
                    echo "Setting up server for escort pilot mode"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "Raven Shield ESCORT"
                    gametype="R6Game.R6EscortPilotGame"
                    ;;
            esac

            # Use the same settings as adversarial
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "MaxPlayers" "16"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "NbTerro" "0"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundTime" "240"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BetweenRoundTime" "45"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BombTime" "45"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFirstPerson" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamThirdPerson" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFreeThirdP" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamGhost" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFadeToBlack" "False"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamTeamOnly" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "FriendlyFire" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "Autobalance" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "TeamKillerPenalty" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AllowRadar" "True"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundsPerMatch" "10"
            crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ForceFPersonWeapon" "True"

            declare -A maps=([0]="Airport" [1]="Alpines" [2]="Bank" [3]="Garage" [4]="Import_Export" 
                           [5]="Island_Dawn" [6]="MeatPacking" [7]="Mountain_High" [8]="Oil_Refinery"
                           [9]="Parade" [10]="Peaks" [11]="Penthouse" [12]="Presidio" [13]="Prison"
                           [14]="Shipyard" [15]="Streets" [16]="Training" [17]="Warehouse")

            for i in {0..31}; do
                if [ ! -z "${maps[$i]}" ]; then
                    crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "Maps[$i]" "${maps[$i]}"
                    crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "GameType[$i]" "$gametype"
                fi
            done
            ;;
        *)
            echo "ERROR: Invalid game preset '$GAME_PRESET'."
            echo "Valid options are: ADVERSARIAL, COOP, DEATHMATCH, TEAMDEATHMATCH, BOMB, HOSTAGERESCUE, ESCORTPILOT."
            exit 1
            ;;
    esac
fi

# Set common server.ini values from environment variables with proper naming
[ ! -z "$NAME" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ServerName" "$NAME"
[ ! -z "$MOTD" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "MOTD" "$MOTD"
[ ! -z "$MAX_PLAYERS" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "MaxPlayers" "$MAX_PLAYERS"
[ ! -z "$ROUND_TIME" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundTime" "$ROUND_TIME"
[ ! -z "$BETWEEN_ROUND_TIME" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BetweenRoundTime" "$BETWEEN_ROUND_TIME"
[ ! -z "$ROUNDS_PER_MATCH" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RoundsPerMatch" "$ROUNDS_PER_MATCH"
[ ! -z "$ROTATE_MAP" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "RotateMap" "$ROTATE_MAP"
[ ! -z "$ADMIN_PASSWORD" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AdminPassword" "$ADMIN_PASSWORD"
[ ! -z "$GAME_PASSWORD" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "GamePassword" "$GAME_PASSWORD"
[ ! -z "$FRIENDLY_FIRE" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "FriendlyFire" "$FRIENDLY_FIRE"
[ ! -z "$FORCE_FIRST_PERSON" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ForceFPersonWeapon" "$FORCE_FIRST_PERSON"
[ ! -z "$CAM_THIRD_PERSON" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamThirdPerson" "$CAM_THIRD_PERSON"
[ ! -z "$CAM_TEAM_ONLY" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamTeamOnly" "$CAM_TEAM_ONLY"
[ ! -z "$NUM_TERRORISTS" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "NbTerro" "$NUM_TERRORISTS"
[ ! -z "$DIFFICULTY_LEVEL" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "DiffLevel" "$DIFFICULTY_LEVEL"
[ ! -z "$AI_BACKUP" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AIBkp" "$AI_BACKUP"
[ ! -z "$BOMB_TIME" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "BombTime" "$BOMB_TIME"
[ ! -z "$CAM_FIRST_PERSON" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFirstPerson" "$CAM_FIRST_PERSON"
[ ! -z "$CAM_FREE_THIRD_P" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFreeThirdP" "$CAM_FREE_THIRD_P"
[ ! -z "$CAM_GHOST" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamGhost" "$CAM_GHOST"
[ ! -z "$CAM_FADE_TO_BLACK" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "CamFadeToBlack" "$CAM_FADE_TO_BLACK"
[ ! -z "$ALLOW_ARM_PATCH" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AllowArmPatch" "$ALLOW_ARM_PATCH"
[ ! -z "$LOUD_FOOT" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "LoudFoot" "$LOUD_FOOT"
[ ! -z "$SHOW_NAMES" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ShowNames" "$SHOW_NAMES"
[ ! -z "$INTERNET_SERVER" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "InternetServer" "$INTERNET_SERVER"
[ ! -z "$AUTOBALANCE" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "Autobalance" "$AUTOBALANCE"
[ ! -z "$TEAM_KILLER_PENALTY" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "TeamKillerPenalty" "$TEAM_KILLER_PENALTY"
[ ! -z "$ALLOW_RADAR" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "AllowRadar" "$ALLOW_RADAR"
[ ! -z "$USE_ADMIN_PASSWORD" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "UseAdminPassword" "$USE_ADMIN_PASSWORD"
[ ! -z "$DEDICATED_SERVER" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "DedicatedServer" "$DEDICATED_SERVER"
[ ! -z "$SPAM_THRESHOLD" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "SpamThreshold" "$SPAM_THRESHOLD"
[ ! -z "$CHAT_LOCK_DURATION" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "ChatLockDuration" "$CHAT_LOCK_DURATION"
[ ! -z "$VOTE_BROADCAST_MAX_FREQUENCY" ] && crudini --set "$SERVER_INI_FILE" "Engine.R6ServerInfo" "VoteBroadcastMaxFrequency" "$VOTE_BROADCAST_MAX_FREQUENCY"

# Process MAP_0 through MAP_31 environment variables
for i in {0..31}; do
    map_var="MAP_${i}"
    gametype_var="GAMETYPE_${i}"
    
    if [ ! -z "${!map_var}" ]; then
        crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "Maps[$i]" "${!map_var}"
        
        # Set game type if specified, validate it first
        if [ ! -z "${!gametype_var}" ]; then
            if validate_gametype "${!gametype_var}"; then
                crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "GameType[$i]" "${!gametype_var}"
            else
                echo "Error: Invalid game type '${!gametype_var}' for map '${!map_var}'."
                exit 1
            fi
        else
            # Default to TDM if no game type specified
            crudini --set "$SERVER_INI_FILE" "Engine.R6MapList" "GameType[$i]" "R6Game.R6TeamDeathMatchGame"
        fi
    fi
done

# Select the mod the server runs ([Core.System] CurrentMod), e.g. MOD=AthenaSword
if [ -n "$MOD" ]; then
    echo "Selecting mod: $MOD"
    crudini --set "$GAMEFILES_DIR/system/$INI_CFG" "Core.System" "CurrentMod" "$MOD"
fi

# Update INI files using the dedicated script
/update_ini.sh "SERVER_SETTING_" "$SERVER_INI_FILE"
/update_ini.sh "RAVENSHIELD_SETTING_" "$GAMEFILES_DIR/system/$INI_CFG"
/update_ini.sh "OPENRVS_SETTING_" "$GAMEFILES_DIR/system/openrvs.ini"

# Define the pattern with wildcards (e.g. "*OpenRVS is up to date*")
OPENRVS_UPTODATE_PATTERN="${OPENRVS_UPTODATE_PATTERN:-*OpenRVS is up to date*}"

# Convert shell wildcards to regex
OPENRVS_UPTODATE_REGEX="^${OPENRVS_UPTODATE_PATTERN//\*/.*}$"

# Registration interval in seconds (default 3600 = 60 minutes)
OPENRVS_REGISTRATION_INTERVAL="${OPENRVS_REGISTRATION_INTERVAL:-3600}"

register_with_openrvs() {
    # Use PUBLIC_IP if provided, otherwise determine current public IP
    local ip port
    if [ -n "$PUBLIC_IP" ]; then
        ip="$PUBLIC_IP"
    else
        ip=$(curl -s https://api.ipify.org || true)
    fi
    if [ -z "$ip" ]; then
        echo "Warning: Could not determine public IP address for OpenRVS registration."
        return 1
    fi
    port="$PORT"
    if [ -z "$port" ]; then
        port=$(crudini --get "$GAMEFILES_DIR/system/$INI_CFG" "URL" "Port")
    fi
    if [ -z "$port" ]; then
        echo "Warning: Could not determine server port for OpenRVS registration."
        return 1
    fi
    local address="${ip}:${port}"

    # Only register if IP has changed
    if [ "$ip" != "$LAST_OPENRVS_IP" ]; then
        echo "Registering server with OpenRVS: $address"
        curl -s -o - -X POST https://openrvs.org/servers/add -d "$address"
        echo "Server registered with OpenRVS: $address"
        export LAST_OPENRVS_IP="$ip"
    else
        echo "OpenRVS registration skipped (IP unchanged: $ip)"
    fi
}

# Start the RavenShield server and optionally register with OpenRVS once it's up
cd $GAMEFILES_DIR/system
OPENRVS_REGISTERED=0
OPENRVS_SERVER_INFO_STARTED=0

wineboot --init

# Start Xvfb
Xvfb :0 -screen 0 1024x768x16 &
sleep 10

wine UCC.exe server ${MOD:+-mod=$MOD} -ini="$INI_CFG" -serverini="$SERVER_CFG" -log 2>&1 | while read -r line; do
    echo "$line"


    # Wait for up-to-date regex before starting go server info sender
    if [[ "$line" =~ $OPENRVS_UPTODATE_REGEX ]] && [[ "$OPENRVS_SERVER_INFO_STARTED" -eq 0 ]]; then
        OPENRVS_SERVER_INFO_STARTED=1
        (
            while true; do
                go run -C /beaconclient/ /beaconclient/beacon.go -port $SERVER_BEACON_PORT
                sleep "$OPENRVS_SERVER_INFO_INTERVAL"
            done
        ) &
    fi

    if [[ "${OPENRVS_MANUAL_REGISTRATION,,}" == "true" ]] && [[ "${INTERNET_SERVER,,}" == "true" ]]; then
        if [[ "$line" =~ $OPENRVS_UPTODATE_REGEX ]] && [[ "$OPENRVS_REGISTERED" -eq 0 ]]; then
            # Register immediately
            register_with_openrvs

            # Start background registration loop if not already running
            if [ -z "$OPENRVS_REGISTRATION_LOOP_STARTED" ]; then
                export OPENRVS_REGISTRATION_LOOP_STARTED=1
                (
                    while true; do
                        sleep "$OPENRVS_REGISTRATION_INTERVAL"
                        register_with_openrvs
                    done
                ) &
            fi
            OPENRVS_REGISTERED=1
        fi
    fi
done