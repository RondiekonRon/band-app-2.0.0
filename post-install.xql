xquery version "3.1";

import module namespace xmldb="http://exist-db.org/xquery/xmldb";
import module namespace sm="http://exist-db.org/xquery/securitymanager";

let $app-root := "/db/apps/band-app"
let $data-root := $app-root || "/data"
let $tracks-root := $data-root || "/tracks"
let $audio-root := $data-root || "/audio"
let $users-group := "band-app-users"
let $readers-group := "band-app-readers"
let $ron-user := "Ron"
let $a := if (not(xmldb:collection-available($data-root))) then xmldb:create-collection($app-root, "data") else ()
let $b := if (not(xmldb:collection-available($tracks-root))) then xmldb:create-collection($data-root, "tracks") else ()
let $c := if (not(xmldb:collection-available($audio-root))) then xmldb:create-collection($data-root, "audio") else ()
let $g := if (not(sm:group-exists($users-group))) then sm:create-group($users-group, "Band-App archive users") else ()
let $gr := if (not(sm:group-exists($readers-group))) then sm:create-group($readers-group, "Band-App archive readers") else ()
let $mgr := if (sm:user-exists($ron-user)) then (sm:add-group-manager($users-group, $ron-user), sm:add-group-manager($readers-group, $ron-user)) else ()
let $p1 := sm:chgrp(xs:anyURI($data-root), $users-group)
let $p2 := sm:chmod(xs:anyURI($data-root), "rwxrwx---")
let $p3 := sm:chgrp(xs:anyURI($tracks-root), $users-group)
let $p4 := sm:chmod(xs:anyURI($tracks-root), "rwxrwx---")
let $p5 := sm:chgrp(xs:anyURI($audio-root), $users-group)
let $p6 := sm:chmod(xs:anyURI($audio-root), "rwxrwx---")
return ()
