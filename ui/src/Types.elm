module Types exposing (..)

type alias Snapshot =
    { system : SystemInfo
    , asus : Maybe AsusState
    , display : DisplayState
    , battery : Maybe BatteryState
    , capabilities : Capabilities
    }

type alias SystemInfo =
    { product : String
    , vendor : String
    , kernel : String
    , os : String
    , sessionType : String
    , desktop : String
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
