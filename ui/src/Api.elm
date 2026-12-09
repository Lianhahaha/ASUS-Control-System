port module Api exposing (requestSnapshot, toElm)

import Json.Decode as Decode
import Json.Encode as Encode


port fromElm : Encode.Value -> Cmd msg


port toElm : (Decode.Value -> msg) -> Sub msg


requestSnapshot : Cmd msg
requestSnapshot =
    fromElm (Encode.object [ ( "kind", Encode.string "getSnapshot" ) ])
