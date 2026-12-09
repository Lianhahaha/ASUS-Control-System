port module Api exposing (requestSnapshot, setAura, toElm)

import Json.Decode as Decode
import Json.Encode as Encode
import Types exposing (AuraRequest)


port fromElm : Encode.Value -> Cmd msg


port toElm : (Decode.Value -> msg) -> Sub msg


requestSnapshot : Cmd msg
requestSnapshot =
    fromElm (Encode.object [ ( "kind", Encode.string "getSnapshot" ) ])


setAura : AuraRequest -> Cmd msg
setAura request =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setAura" )
            , ( "data"
              , Encode.object
                    [ ( "mode", Encode.int request.mode )
                    , ( "colour1", Encode.list Encode.int request.colour1 )
                    , ( "colour2", Encode.list Encode.int request.colour2 )
                    , ( "speed", Encode.string request.speed )
                    , ( "direction", Encode.string request.direction )
                    , ( "brightness", Encode.int request.brightness )
                    ]
              )
            ]
        )
