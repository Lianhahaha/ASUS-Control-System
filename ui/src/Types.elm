module Types exposing (..)

type alias Snapshot =
    { system : SystemInfo
    , hardware : Hardware
    , asus : Maybe AsusState
    , display : DisplayState
    , appearance : AppearanceState
    , battery : Maybe BatteryState
    , health : SystemHealth
    , resources : ResourcesState
    , capabilities : Capabilities
    }

type alias SystemHealth =
    { cpuTemp : Maybe Float
    , gpuTemp : Maybe Float
    , fanRpm : Maybe Int
    , powerWatts : Maybe Float
    }

type alias ResourcesState =
    { memory : Maybe MemoryState
    , topMemory : List MemoryApp
    , graphicsBytes : Int
    , otherBytes : Int
    , storage : List StorageVolume
    }

type alias MemoryApp =
    { name : String
    , processes : Int
    , bytes : Int
    , compressedBytes : Int
    }

type alias MemoryState =
    { totalBytes : Int
    , usedBytes : Int
    , availableBytes : Int
    , swapTotalBytes : Int
    , swapUsedBytes : Int
    }

type alias StorageVolume =
    { name : String
    , mount : String
    , totalBytes : Int
    , usedBytes : Int
    , freeBytes : Int
    }

type alias LiveState =
    { asus : Maybe AsusState
    , display : DisplayState
    , battery : Maybe BatteryState
    , health : SystemHealth
    , resources : ResourcesState
    }

type alias SystemInfo =
    { product : String
    , vendor : String
    , kernel : String
    , os : String
    , sessionType : String
    , desktop : String
    }

type alias Hardware =
    { cpu : String
    , cores : Int
    , threads : Int
    , maxMhz : Maybe Int
    , gpus : List String
    , disks : List Disk
    , network : List String
    , bios : Maybe String
    , board : Maybe String
    , batteryModel : Maybe String
    , batteryDesignWh : Maybe Float
    }

type alias Disk =
    { model : String
    , sizeBytes : Int
    }

type alias AsusState =
    { daemonVersion : String
    , profiles : ProfileState
    , aura : Maybe AuraState
    , charge : Maybe ArmouryAttr
    , chargeThreshold : Maybe Int
    , dgpu : Maybe ArmouryAttr
    }

type alias ProfileState =
    { current : Int
    , currentLabel : String
    , choices : List ProfileChoice
    , onAc : Int
    , onAcLabel : String
    , onBattery : Int
    , onBatteryLabel : String
    }

type alias ProfileChoice =
    { value : Int
    , label : String
    }

type alias AuraState =
    { mode : Int
    , modeLabel : String
    , colour1 : List Int
    , colour2 : List Int
    , speed : String
    , direction : String
    , brightness : Int
    , modes : List AuraMode
    }

type alias AuraMode =
    { id : Int
    , label : String
    }

type alias AuraRequest =
    { mode : Int
    , colour1 : List Int
    , colour2 : List Int
    , speed : String
    , direction : String
    , brightness : Int
    }

type alias ArmouryAttr =
    { name : String
    , current : Int
    , currentLabel : String
    , possible : List ArmouryOption
    }

type alias ArmouryOption =
    { value : Int
    , label : String
    }

type alias DisplayState =
    { outputs : List DisplayOutput
    , brightness : Maybe Int
    , screenOffWhenIdle : Bool
    , error : Maybe String
    }

type alias DisplayOutput =
    { name : String
    , enabled : Bool
    , connected : Bool
    , currentMode : String
    , scale : Float
    , rotation : Int
    , modes : List DisplayMode
    }

type alias DisplayMode =
    { id : String
    , name : String
    , width : Int
    , height : Int
    , refresh : Float
    }

type alias AppearanceState =
    { wallpapers : List WallpaperItem
    , currentWallpaper : Maybe String
    , currentWallpaperUrl : Maybe String
    , lockWallpaper : Maybe String
    , lockWallpaperUrl : Maybe String
    , lookandfeel : List NamedId
    , currentLookandfeel : String
    , colorSchemes : List String
    , currentColorScheme : String
    , desktopThemes : List String
    , currentDesktopTheme : String
    , iconThemes : List String
    , currentIconTheme : String
    , cursorThemes : List NamedId
    , currentCursorTheme : String
    , nightLight : NightLightState
    , liveWallpapers : List LiveWallpaper
    , currentLiveWallpaper : Maybe String
    , error : Maybe String
    }

type alias LiveWallpaper =
    { name : String
    , path : String
    , previewUrl : Maybe String
    , width : Int
    , height : Int
    , seconds : Float
    }

type alias WallpaperItem =
    { name : String
    , path : String
    , previewUrl : Maybe String
    }

type alias NamedId =
    { id : String
    , name : String
    }

type alias NightLightState =
    { enabled : Bool
    , temperature : Int
    }

type WallpaperTarget
    = DesktopWallpaper
    | LockWallpaper

type alias BatteryState =
    { capacity : Int
    , status : String
    , cycles : Maybe Int
    , health : Maybe Float
    }

type alias Capabilities =
    { asusd : Bool
    , aura : Bool
    , kscreen : Bool
    , powerProfilesDaemon : Bool
    , warnings : List String
    }
