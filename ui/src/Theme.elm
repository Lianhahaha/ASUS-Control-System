module Theme exposing (Look, accents, colours, decoder, default)

{-| The app's own look. The ids are the `data-colours` and `data-accent` values
in ui/css/themes.css; bridge.js puts them on the page and remembers them.
-}

import Json.Decode as Json


type alias Look =
    { colours : String
    , accent : String
    }


default : Look
default =
    { colours = "tuf", accent = "gold" }


colours : List ( String, String )
colours =
    [ ( "tuf", "TUF green" )
    , ( "graphite", "Graphite" )
    , ( "midnight", "Midnight" )
    , ( "black", "Black" )
    , ( "light", "Light" )
    ]


accents : List ( String, String )
accents =
    [ ( "gold", "Gold" )
    , ( "orange", "Orange" )
    , ( "red", "Red" )
    , ( "green", "Green" )
    , ( "blue", "Blue" )
    , ( "violet", "Violet" )
    ]


{-| Reads what was saved, replacing anything this version doesn't know.
-}
decoder : Json.Decoder Look
decoder =
    let
        known options fallback name =
            Json.oneOf [ Json.field name Json.string, Json.succeed fallback ]
                |> Json.map
                    (\id ->
                        if List.any (\( option, _ ) -> option == id) options then
                            id

                        else
                            fallback
                    )
    in
    Json.map2 Look
        (known colours default.colours "colours")
        (known accents default.accent "accent")
