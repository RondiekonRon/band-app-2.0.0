xquery version "3.1";

import module namespace request="http://exist-db.org/xquery/request";
import module namespace response="http://exist-db.org/xquery/response";
import module namespace app="http://rondiekon.nl/app" at "app.xqm";

let $upload := app:upload-action()
let $target :=
    if (request:get-parameter("mode", "") = "upload") then
        concat(request:get-context-path(), "/apps/band-app/index.html?mode=library")
    else
        concat(request:get-context-path(), "/apps/band-app/index.html")
return
    response:redirect-to(xs:anyURI($target))
