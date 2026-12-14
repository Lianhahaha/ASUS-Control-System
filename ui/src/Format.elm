module Format exposing (bytes, capitalize, celsius, orUnknown, percent, product, rpm, used)

{-| Readings as text. A missing reading is always an en dash.
-}


orUnknown : (a -> String) -> Maybe a -> String
orUnknown toText reading =
    Maybe.withDefault "–" (Maybe.map toText reading)


celsius : Float -> String
celsius temperature =
    String.fromInt (round temperature) ++ " °C"


rpm : Int -> String
rpm speed =
    String.fromInt speed ++ " RPM"


percent : Int -> String
percent amount =
    String.fromInt amount ++ "%"


bytes : Int -> String
bytes count =
    let
        gib =
            toFloat count / 1073741824
    in
    if gib >= 100 then
        String.fromInt (round gib) ++ " GB"

    else if gib >= 1 then
        String.fromFloat (toFloat (round (gib * 10)) / 10) ++ " GB"

    else
        String.fromInt (round (toFloat count / 1048576)) ++ " MB"


used : Int -> Int -> String
used part whole =
    bytes part ++ " of " ++ bytes whole


{-| DMI names repeat the board name after an underscore.
-}
product : String -> String
product name =
    name
        |> String.split "_"
        |> List.head
        |> Maybe.withDefault name


capitalize : String -> String
capitalize text =
    case String.uncons text of
        Just ( first, rest ) ->
            String.cons (Char.toUpper first) rest

        Nothing ->
            text
