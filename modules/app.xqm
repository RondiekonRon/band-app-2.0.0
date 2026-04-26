xquery version "3.1";

module namespace app="http://rondiekon.nl/app";

declare namespace templates="http://exist-db.org/xquery/html-templating";
declare namespace output="http://www.w3.org/2010/xslt-xquery-serialization";

import module namespace request="http://exist-db.org/xquery/request";
import module namespace session="http://exist-db.org/xquery/session";
import module namespace xmldb="http://exist-db.org/xquery/xmldb";
import module namespace util="http://exist-db.org/xquery/util";
import module namespace sm="http://exist-db.org/xquery/securitymanager";

declare variable $app:app-root := "/db/apps/band-app";
declare variable $app:data-root := $app:app-root || "/data";
declare variable $app:tracks-root := $app:data-root || "/tracks";
declare variable $app:audio-root := $app:data-root || "/audio";
declare variable $app:users-group := "band-app-users";
declare variable $app:readers-group := "band-app-readers";
declare variable $app:admin-user := "Ron";
declare variable $app:protected-users := ("SYSTEM", "admin", "guest", "nobody");
declare variable $app:blocked-users-doc := $app:data-root || "/blocked-users.xml";

declare function app:param($name as xs:string, $default as xs:string?) as xs:string? {
    let $value := request:get-parameter($name, ())
    return if (exists($value) and normalize-space($value) != "") then normalize-space($value) else $default
};

declare function app:ensure-collections() as empty-sequence() {
    let $a := if (not(xmldb:collection-available($app:data-root))) then xmldb:create-collection($app:app-root, "data") else ()
    let $b := if (not(xmldb:collection-available($app:tracks-root))) then xmldb:create-collection($app:data-root, "tracks") else ()
    let $c := if (not(xmldb:collection-available($app:audio-root))) then xmldb:create-collection($app:data-root, "audio") else ()
    let $d :=
        if (not(doc-available($app:blocked-users-doc))) then
            xmldb:store($app:data-root, "blocked-users.xml", <blocked-users/>)
        else ()
    let $secure-blocked :=
        if (sm:group-exists($app:users-group)) then
            try {
                sm:chgrp(xs:anyURI($app:blocked-users-doc), $app:users-group),
                sm:chmod(xs:anyURI($app:blocked-users-doc), "rw-rw----")
            } catch * { () }
        else ()
    let $secure-data :=
        if (app:is-admin-user() and sm:group-exists($app:users-group)) then
            try {
                sm:chgrp(xs:anyURI($app:data-root), $app:users-group),
                sm:chmod(xs:anyURI($app:data-root), "rwxrwx---"),
                sm:chgrp(xs:anyURI($app:tracks-root), $app:users-group),
                sm:chmod(xs:anyURI($app:tracks-root), "rwxrwx---"),
                sm:chgrp(xs:anyURI($app:audio-root), $app:users-group),
                sm:chmod(xs:anyURI($app:audio-root), "rwxrwx---")
            } catch * { () }
        else ()
    return ()
};

declare function app:is-logged-in() as xs:boolean {
    exists(session:get-attribute("band-app-user"))
};

declare function app:current-user() as xs:string? {
    session:get-attribute("band-app-user") ! string(.)
};

declare function app:user-groups($username as xs:string?) as xs:string* {
    if (exists($username) and $username != "") then
        try { sm:get-user-groups($username) } catch * { () }
    else ()
};

declare function app:has-group($username as xs:string?, $group as xs:string) as xs:boolean {
    some $g in app:user-groups($username) satisfies $g = $group
};

declare function app:can-read-archive() as xs:boolean {
    let $user := app:current-user()
    return app:is-logged-in() and (app:is-admin-user() or app:has-group($user, $app:users-group) or app:has-group($user, $app:readers-group))
};

declare function app:can-upload-archive() as xs:boolean {
    let $user := app:current-user()
    return app:is-logged-in() and (app:is-admin-user() or app:has-group($user, $app:users-group))
};

declare function app:user-role($username as xs:string?) as xs:string {
    if (app:is-blocked-user($username)) then 'geblokkeerd'
    else if (app:is-admin-user() and $username = app:current-user()) then 'admin'
    else if (app:has-group($username, $app:users-group)) then 'upload'
    else if (app:has-group($username, $app:readers-group)) then 'lezen'
    else 'geen toegang'
};

declare function app:is-admin-user() as xs:boolean {
    let $user := app:current-user()
    let $is-dba :=
        if (exists($user) and $user != "") then
            try { sm:is-dba($user) } catch * { false() }
        else false()
    return exists($user) and ($user = $app:admin-user or $is-dba)
};

declare function app:can-use-archive() as xs:boolean {
    app:can-read-archive()
};

declare function app:is-localhost-request() as xs:boolean {
    let $host := lower-case(normalize-space(string((request:get-header("X-Forwarded-Host"), request:get-header("Host"), request:get-hostname())[1])))
    return starts-with($host, "localhost") or starts-with($host, "127.0.0.1") or starts-with($host, "[::1]") or starts-with($host, "::1")
};

declare function app:is-secure-request() as xs:boolean {
    let $scheme := lower-case(normalize-space(string(request:get-scheme())))
    let $url := lower-case(normalize-space(string(request:get-url())))
    let $proto := lower-case(normalize-space(string((request:get-header("X-Forwarded-Proto"), request:get-header("Front-End-Https"), request:get-header("X-Forwarded-Ssl"), request:get-header("HTTPS"))[1])))
    let $port := try { request:get-server-port() } catch * { 0 }
    return $scheme = "https"
        or starts-with($url, "https://")
        or $proto = ("https", "on")
        or $port = 8443
        or app:is-localhost-request()
};

declare function app:flash() as xs:string? {
    let $msg := session:get-attribute("band-app-flash")
    let $remove := if (exists($msg)) then session:remove-attribute("band-app-flash") else ()
    return $msg ! string(.)
};

declare function app:set-flash($msg as xs:string) as empty-sequence() {
    session:set-attribute("band-app-flash", $msg)
};

declare function app:base-file-name($name as xs:string?) as xs:string {
    let $clean := if (exists($name)) then normalize-space($name) else ''
    let $unix := replace($clean, '\\', '/')
    return if ($unix = '') then '' else tokenize($unix, '/')[last()]
};

declare function app:normalize-file-stem($name as xs:string?) as xs:string {
    let $base := app:base-file-name($name)
    let $stem := if (contains($base, '.')) then string-join(tokenize($base, '\.')[position() lt last()], '.') else $base
    let $folded := lower-case(normalize-space($stem))
    let $spaces := replace($folded, '\s+', '_')
    let $safe := replace($spaces, '[^a-z0-9_-]+', '_')
    let $collapsed := replace($safe, '_+', '_')
    let $trimmed := replace(replace($collapsed, '^[_-]+', ''), '[_-]+$', '')
    return if ($trimmed != '') then $trimmed else 'track'
};

declare function app:normalized-upload-name($name as xs:string?) as xs:string {
    app:normalize-file-stem($name) || '.' || app:file-extension($name)
};

declare function app:file-extension($name as xs:string?) as xs:string {
    let $base := app:base-file-name($name)
    return
        if ($base != '' and contains($base, '.')) then lower-case(tokenize($base, '\.')[last()]) else 'bin'
};

declare function app:allowed-audio($name as xs:string?) as xs:boolean {
    app:file-extension($name) = ("mp3", "wav", "ogg", "m4a", "flac")
};

declare function app:mime-type($name as xs:string?) as xs:string {
    let $ext := app:file-extension($name)
    return
        if ($ext = "mp3") then "audio/mpeg"
        else if ($ext = "wav") then "audio/wav"
        else if ($ext = "ogg") then "audio/ogg"
        else if ($ext = "m4a") then "audio/mp4"
        else if ($ext = "flac") then "audio/flac"
        else "application/octet-stream"
};

declare function app:track-doc-name($id as xs:string) as xs:string {
    $id || ".xml"
};

declare function app:audio-file-name($id as xs:string, $upload-name as xs:string?) as xs:string {
    $id || '-' || app:normalize-file-stem($upload-name) || "." || app:file-extension($upload-name)
};

declare function app:track-uri($audio-file as xs:string) as xs:string {
    "data/audio/" || $audio-file
};

declare function app:secure-stored-resource($path as xs:string, $mode as xs:string) as empty-sequence() {
    if (sm:group-exists($app:users-group)) then
        try {
            sm:chgrp(xs:anyURI($path), $app:users-group),
            sm:chmod(xs:anyURI($path), $mode)
        } catch * { () }
    else ()
};

declare function app:blocked-users() as xs:string* {
    let $dummy := app:ensure-collections()
    return
        if (doc-available($app:blocked-users-doc)) then
            doc($app:blocked-users-doc)/blocked-users/user/@name ! string(.)
        else ()
};

declare function app:is-blocked-user($username as xs:string?) as xs:boolean {
    exists($username) and normalize-space($username) != "" and $username = app:blocked-users()
};

declare function app:set-user-blocked($username as xs:string, $blocked as xs:boolean) as empty-sequence() {
    let $dummy := app:ensure-collections()
    let $doc := doc($app:blocked-users-doc)
    let $existing := $doc/blocked-users/user[@name = $username]
    return
        if ($blocked) then
            if (exists($existing)) then ()
            else update insert <user name="{$username}" blocked-at="{current-dateTime()}" blocked-by="{app:current-user()}"/> into $doc/blocked-users
        else
            if (exists($existing)) then update delete $existing else ()
};

declare function app:set-user-role($username as xs:string, $role as xs:string) as empty-sequence() {
    if (not(sm:user-exists($username))) then ()
    else
        let $drop-upload := try { if (sm:group-exists($app:users-group) and app:has-group($username, $app:users-group)) then sm:remove-group-member($app:users-group, $username) else () } catch * { () }
        let $drop-reader := try { if (sm:group-exists($app:readers-group) and app:has-group($username, $app:readers-group)) then sm:remove-group-member($app:readers-group, $username) else () } catch * { () }
        return
            if ($role = 'upload') then
                try { sm:add-group-member($app:users-group, $username) } catch * { () }
            else if ($role = 'read') then
                try { sm:add-group-member($app:readers-group, $username) } catch * { () }
            else ()
};

declare function app:user-status($username as xs:string?) as xs:string {
    if (app:is-blocked-user($username)) then "geblokkeerd"
    else if (app:has-group($username, $app:users-group)) then "upload"
    else if (app:has-group($username, $app:readers-group)) then "alleen lezen"
    else "geen toegang"
};

declare function app:security-message() as xs:string? {
    if (app:is-secure-request()) then ()
    else "Beveiligde verbinding vereist voor login, beheer en uploads. Gebruik HTTPS of zet eXist-db achter een reverse proxy die X-Forwarded-Proto=https doorgeeft. Voor lokaal testen op localhost blijft toegang toegestaan."
};

declare function app:login-action() as empty-sequence() {
    let $method := lower-case(request:get-method())
    let $action := app:param("action", "")
    return
        if ($action = "logout") then (
            session:invalidate(),
            ()
        )
        else if ($method = "post" and $action = "login") then
            if (not(app:is-secure-request())) then
                app:set-flash("Inloggen is geblokkeerd op een onbeveiligde verbinding. Gebruik HTTPS of een reverse proxy met X-Forwarded-Proto=https.")
            else
                let $user := app:param("user", "")
                let $password := string(request:get-parameter("password", ""))
                let $session := session:create()
                let $ok := if ($user != "" and $password != "") then xmldb:login("/db", $user, $password, true()) else false()
                return
                    if ($ok and app:is-blocked-user($user)) then (
                        session:remove-attribute("band-app-user"),
                        app:set-flash("Dit account is voor Band-App geblokkeerd. Neem contact op met Ron.")
                    )
                    else if ($ok) then (
                        session:set-attribute("band-app-user", $user),
                        session:set-attribute("band-app-login-ts", string(current-dateTime())),
                        app:set-flash("Ingelogd als " || $user || ".")
                    ) else (
                        session:remove-attribute("band-app-user"),
                        app:set-flash("Inloggen mislukt. Gebruik een geldige eXist-db gebruiker.")
                    )
        else ()
};

declare function app:upload-action() as empty-sequence() {
    let $action := app:param("action", "")
    return
        if ($action = "upload" and app:can-upload-archive()) then
            if (not(app:is-secure-request())) then
                app:set-flash("Upload geblokkeerd: gebruik een beveiligde verbinding.")
            else
                let $dummy := app:ensure-collections()
                let $title := app:param("title", "")
                let $artist := app:param("artist", "")
                let $year := app:param("year", "")
                let $album := app:param("album", "")
                let $genre := app:param("genre", "")
                let $tags := app:param("tags", "")
                let $notes := request:get-parameter("notes", "")
                let $filename := request:get-uploaded-file-name("audio")
                let $normalized-name := app:normalized-upload-name($filename)
                let $data := request:get-uploaded-file-data("audio")
                let $id := util:uuid()
                return
                    if (not(app:allowed-audio($filename))) then
                        app:set-flash("Upload afgebroken: alleen mp3, wav, ogg, m4a en flac zijn toegestaan.")
                    else if (empty($data)) then
                        app:set-flash("Upload afgebroken: er is geen audiobestand ontvangen.")
                    else
                        let $audio-file := app:audio-file-name($id, $filename)
                        let $audio-store := xmldb:store($app:audio-root, $audio-file, $data, app:mime-type($filename))
                        let $audio-secure := app:secure-stored-resource($app:audio-root || "/" || $audio-file, "rw-rw----")
                        let $xml :=
                            <track id="{$id}">
                                <title>{$title}</title>
                                <artist>{$artist}</artist>
                                <year>{$year}</year>
                                <album>{$album}</album>
                                <genre>{$genre}</genre>
                                <tags>{
                                    for $tag in tokenize($tags, "\s*,\s*")
                                    return if ($tag != "") then <tag>{$tag}</tag> else ()
                                }</tags>
                                <notes>{$notes}</notes>
                                <file original-name="{$filename}" normalized-name="{$normalized-name}" mime-type="{app:mime-type($filename)}" size="{request:get-uploaded-file-size('audio')}" collection="{$app:audio-root}">{$audio-file}</file>
                                <created>{current-dateTime()}</created>
                                <created-by>{app:current-user()}</created-by>
                            </track>
                        let $xml-store := xmldb:store($app:tracks-root, app:track-doc-name($id), $xml)
                        let $xml-secure := app:secure-stored-resource($app:tracks-root || "/" || app:track-doc-name($id), "rw-rw----")
                        let $flash-name := if ($title != "") then $title else $normalized-name
                        return app:set-flash("Track opgeslagen: " || $flash-name)
        else ()
};

declare function app:admin-action() as empty-sequence() {
    let $action := app:param("action", "")
    return
        if ($action = "create-user" and app:is-admin-user()) then
            if (not(app:is-secure-request())) then
                app:set-flash("Administratie is geblokkeerd op een onbeveiligde verbinding.")
            else
                let $username := app:param("new-username", "")
                let $password := request:get-parameter("new-password", "")
                let $full-name := app:param("new-full-name", "")
                let $description := app:param("new-description", "Band-App gebruiker")
                let $role := app:param("new-role", "upload")
                let $group := if ($role = "read") then $app:readers-group else $app:users-group
                return
                    if ($username = "" or $password = "") then
                        app:set-flash("Gebruiker aanmaken mislukt: gebruikersnaam en wachtwoord zijn verplicht.")
                    else if (sm:user-exists($username)) then
                        app:set-flash("Gebruiker aanmaken mislukt: " || $username || " bestaat al.")
                    else
                        try {
                            sm:create-account($username, $password, ($group), $full-name, $description),
                            app:set-flash("Gebruiker aangemaakt: " || $username || " (" || (if ($role = "read") then "alleen lezen" else "upload") || ").")
                        } catch * {
                            app:set-flash("Gebruiker aanmaken mislukt. Zorg dat Ron DBA-rechten heeft of voer dit uit met een DBA-account.")
                        }
        else if ($action = "set-role" and app:is-admin-user()) then
            if (not(app:is-secure-request())) then
                app:set-flash("Administratie is geblokkeerd op een onbeveiligde verbinding.")
            else
                let $username := app:param("role-username", "")
                let $role := app:param("role-value", "read")
                return
                    if ($username = "" or $username = $app:admin-user or $username = app:current-user() or $username = $app:protected-users) then
                        app:set-flash("Deze gebruiker kan niet via Band-App van rol worden gewijzigd.")
                    else if (not(sm:user-exists($username))) then
                        app:set-flash("Gebruiker niet gevonden: " || $username || ".")
                    else (
                        app:set-user-role($username, $role),
                        app:set-flash("Rol bijgewerkt voor " || $username || ": " || (if ($role = "read") then "alleen lezen" else "upload") || ".")
                    )
        else if ($action = "block-user" and app:is-admin-user()) then
            if (not(app:is-secure-request())) then
                app:set-flash("Administratie is geblokkeerd op een onbeveiligde verbinding.")
            else
                let $username := app:param("block-username", "")
                return
                    if ($username = "" or $username = $app:admin-user or $username = app:current-user() or $username = $app:protected-users) then
                        app:set-flash("Deze gebruiker kan niet via Band-App worden geblokkeerd.")
                    else if (not(sm:user-exists($username))) then
                        app:set-flash("Gebruiker niet gevonden: " || $username || ".")
                    else (
                        app:set-user-blocked($username, true()),
                        app:set-flash("Gebruiker geblokkeerd voor Band-App: " || $username || ".")
                    )
        else if ($action = "unblock-user" and app:is-admin-user()) then
            if (not(app:is-secure-request())) then
                app:set-flash("Administratie is geblokkeerd op een onbeveiligde verbinding.")
            else
                let $username := app:param("unblock-username", "")
                return
                    if ($username = "") then
                        app:set-flash("Geen gebruiker opgegeven om te deblokkeren.")
                    else (
                        app:set-user-blocked($username, false()),
                        app:set-flash("Gebruiker gedeblokkeerd voor Band-App: " || $username || ".")
                    )
        else if ($action = "delete-user" and app:is-admin-user()) then
            if (not(app:is-secure-request())) then
                app:set-flash("Administratie is geblokkeerd op een onbeveiligde verbinding.")
            else
                let $username := app:param("delete-username", "")
                return
                    if ($username = "" or $username = $app:admin-user or $username = app:current-user() or $username = $app:protected-users) then
                        app:set-flash("Deze gebruiker kan niet via Band-App worden verwijderd.")
                    else if (not(sm:user-exists($username))) then
                        app:set-flash("Gebruiker niet gevonden: " || $username || ".")
                    else
                        try {
                            app:set-user-blocked($username, false()),
                            sm:remove-account($username),
                            if (sm:group-exists($username)) then sm:remove-group($username) else (),
                            app:set-flash("Gebruiker verwijderd: " || $username || ".")
                        } catch * {
                            app:set-flash("Gebruiker verwijderen mislukt. Controleer of Ron DBA-rechten heeft en of het geen systeemaccount is.")
                        }
        else ()
};

declare function app:bootstrap() as map(*) {
    let $login := app:login-action()
    let $upload := app:upload-action()
    let $admin := app:admin-action()
    let $user := app:current-user()
    return map {
        "user": $user,
        "logged-in": app:is-logged-in(),
        "is-admin": app:is-admin-user(),
        "can-use-archive": app:can-use-archive(),
        "can-upload": app:can-upload-archive(),
        "secure-request": app:is-secure-request(),
        "security-message": app:security-message(),
        "flash": app:flash(),
        "mode": app:param("mode", "home"),
        "selected-id": app:param("id", "")
    }
};

declare function app:model($node as node(), $model as map(*)) as map(*) {
    app:bootstrap()
};

declare function app:title($node as node(), $model as map(*)) as xs:string {
    "Band-App"
};

declare function app:nav-link($href as xs:string, $label as xs:string, $active as xs:boolean) as element(a) {
    if ($active) then
        <a href="{$href}" class="active">{$label}</a>
    else
        <a href="{$href}">{$label}</a>
};

declare function app:nav-menu($node as node(), $model as map(*)) as node()* {
    let $mode := string($model?mode)
    return
        <ul class="nav-list">
            <li>{app:nav-link("index.html", "Home", $mode = "home")}</li>
            {if ($model?logged-in and $model?can-use-archive) then <li>{app:nav-link("index.html?mode=library", "Bibliotheek", $mode = ("library", "detail"))}</li> else ()}
            {if ($model?logged-in and $model?can-upload) then <li>{app:nav-link("index.html?mode=upload", "Upload", $mode = "upload")}</li> else ()}
            {if ($model?is-admin) then <li>{app:nav-link("index.html?mode=admin", "Beheer", $mode = "admin")}</li> else ()}
        </ul>
};



declare function app:page-menu($node as node(), $model as map(*)) as node()* {
    if (not($model?logged-in)) then ()
    else
        <section class="panel page-nav-panel">
            <nav class="page-nav" aria-label="App navigatie">
                {app:nav-link("index.html", "Home", $model?mode = "home")}
                {if ($model?can-use-archive) then app:nav-link("index.html?mode=library", "Bibliotheek", $model?mode = ("library", "detail")) else ()}
                {if ($model?can-upload) then app:nav-link("index.html?mode=upload", "Upload", $model?mode = "upload") else ()}
                {if ($model?is-admin) then app:nav-link("index.html?mode=admin", "Administratie", $model?mode = "admin") else ()}
                <form method="post" action="index.html" class="inline-nav-form">
                    <input type="hidden" name="action" value="logout"/>
                    <button class="btn btn-secondary small" type="submit">Uitloggen</button>
                </form>
            </nav>
        </section>
};

declare function app:nav-user($node as node(), $model as map(*)) as node()* {
    let $user := $model?user
    return
        if ($model?logged-in) then
            <div class="user-badge">Ingelogd als <strong>{$user}</strong></div>
        else
            <div class="user-badge muted">Niet ingelogd</div>
};

declare function app:nav-admin-link($node as node(), $model as map(*)) as node()* {
    if ($model?is-admin) then <a href="index.html?mode=admin">Beheer</a> else ()
};

declare function app:flash-message($node as node(), $model as map(*)) as node()* {
    if (exists($model?flash) and normalize-space($model?flash) != "") then
        <div class="flash">{$model?flash}</div>
    else ()
};

declare function app:security-banner($node as node(), $model as map(*)) as node()* {
    if (exists($model?security-message) and normalize-space($model?security-message) != "") then
        <div class="security-banner">{$model?security-message}</div>
    else ()
};

declare function app:home($node as node(), $model as map(*)) as node()* {
    if ($model?logged-in and $model?can-use-archive) then
        <section class="panel hero-panel">
            <div>
                <span class="eyebrow">Band-archief</span>
                <h1>Upload, beschrijf en beluister je muziek</h1>
                <p class="lead">Deze app bewaart audiobestanden als binary resources en metadata als XML, zodat je een doorzoekbaar muziekarchief opbouwt.</p>
                <div class="actions">
                    { if ($model?can-upload) then <a class="btn btn-primary" href="index.html?mode=upload">Nieuwe track uploaden</a> else () }
                    <a class="btn btn-secondary" href="index.html?mode=library">Bibliotheek openen</a>
                </div>
            </div>
            <div class="stats-grid">{
                let $tracks := app:tracks()
                return (
                    <div class="mini-stat"><strong>{count($tracks)}</strong><span>tracks</span></div>,
                    <div class="mini-stat"><strong>{count(distinct-values($tracks/artist ! normalize-space(.))[. != ""])}</strong><span>artiesten</span></div>,
                    <div class="mini-stat"><strong>{count($tracks/tags/tag)}</strong><span>tags</span></div>
                )
            }</div>
        </section>
    else if ($model?logged-in) then
        <section class="panel hero-panel">
            <div>
                <span class="eyebrow">Band-archief</span>
                <h1>Je bent ingelogd, maar hebt nog geen archieftoegang</h1>
                <p class="lead">Vraag Ron om jouw account toe te voegen als uploader of lezer. Uploaders komen in <code>{$app:users-group}</code>; lezers in <code>{$app:readers-group}</code>.</p>
            </div>
            <div class="panel inset">
                <p>Huidige gebruiker: <strong>{$model?user}</strong></p>
                <p>Beheerder Ron kan gebruikers toevoegen via de beheerpagina.</p>
            </div>
        </section>
    else
        <section class="panel hero-panel">
            <div>
                <span class="eyebrow">Band-archief</span>
                <h1>Log in om uploads en beheer te gebruiken</h1>
                <p class="lead">Gebruik een bestaande gebruikersnaam en wachtwoord. Na inloggen kun je audio uploaden, metadata opslaan en tracks afspelen.</p>
            </div>
            <div class="panel inset">
                <form method="post" action="index.html" class="form-grid" autocomplete="off">
                    <input type="hidden" name="action" value="login"/>
                    <label>
                        <span>Gebruikersnaam</span>
                        <input type="text" name="user" required="required"/>
                    </label>
                    <label>
                        <span>Wachtwoord</span>
                        <input type="password" name="password" required="required"/>
                    </label>
                    <button class="btn btn-primary" type="submit">Inloggen</button>
                </form>
            </div>
        </section>
};

declare function app:upload-form($node as node(), $model as map(*)) as node()* {
    if (not($model?logged-in)) then
        <section class="panel"><p>Log eerst in om nieuwe muziek toe te voegen.</p></section>
    else if (not($model?can-upload)) then
        <section class="panel"><p>Je hebt alleen leesrechten en kunt geen muziek uploaden. Neem contact op met Ron als je uploadrechten nodig hebt.</p></section>
    else
        <section class="panel">
            <div class="section-header">
                <h2>Nieuwe track uploaden</h2>
                <p>Upload een audiobestand en vul de metadata in. De audio wordt opgeslagen onder <code>/db/apps/band-app/data/audio</code> en de metadata onder <code>/db/apps/band-app/data/tracks</code>.</p>
            </div>
            <form method="post" action="modules/upload.xql?mode=upload&amp;action=upload" enctype="multipart/form-data" class="form-grid upload-form">
                <label>
                    <span>Titel</span>
                    <input type="text" name="title" required="required"/>
                </label>
                <label>
                    <span>Artiest / band</span>
                    <input type="text" name="artist" placeholder="Rondiekon"/>
                </label>
                <label>
                    <span>Jaar</span>
                    <input type="text" name="year" placeholder="2026"/>
                </label>
                <label>
                    <span>Album</span>
                    <input type="text" name="album" placeholder="Album of project"/>
                </label>
                <label>
                    <span>Genre</span>
                    <input type="text" name="genre" placeholder="rock, synthpop, live demo..."/>
                </label>
                <label class="full">
                    <span>Tags</span>
                    <input type="text" name="tags" placeholder="demo, live, piano"/>
                </label>
                <label class="full">
                    <span>Notities</span>
                    <textarea name="notes" rows="5" placeholder="Opname- of arrangeernotities"></textarea>
                </label>
                <label class="full upload-box">
                    <span>Audiobestand</span>
                    <input type="file" name="audio" accept=".mp3,.wav,.ogg,.m4a,.flac,audio/*" required="required"/>
                    <p class="upload-help">Bestandsnamen worden automatisch genormaliseerd: spaties worden underscores en vreemde tekens worden verwijderd.</p>
                    <p class="id3-status" data-id3-status="true">Kies een MP3-bestand om ID3-tags automatisch over te nemen.</p>
                </label>
                <div class="full actions">
                    <button class="btn btn-primary" type="submit">Opslaan</button>
                    <a class="btn btn-secondary" href="index.html?mode=library">Naar bibliotheek</a>
                </div>
            </form>
        </section>
};

declare function app:tracks() as element(track)* {
    if (xmldb:collection-available($app:tracks-root)) then
        for $track in collection($app:tracks-root)/track
        let $created := if ($track/created castable as xs:dateTime) then xs:dateTime($track/created) else xs:dateTime("1970-01-01T00:00:00")
        order by $created descending
        return $track
    else ()
};

declare function app:library($node as node(), $model as map(*)) as node()* {
    if (not($model?can-use-archive)) then
        <section class="panel"><p>Je hebt geen toegang tot de bibliotheek.</p></section>
    else
        let $tracks := app:tracks()
        return
            <section class="panel">
                <div class="section-header">
                    <h2>Bibliotheek</h2>
                    <p>{count($tracks)} track(s) in het archief.</p>
                </div>
                {
                    if (empty($tracks)) then
                        <p>Er zijn nog geen tracks opgeslagen.</p>
                    else
                        <div class="track-list">
                            {
                                for $track in subsequence($tracks, 1, 100)
                                let $id := string($track/@id)
                                let $title := normalize-space(string($track/title))
                                let $artist := normalize-space(string($track/artist))
                                let $genre := normalize-space(string($track/genre))
                                let $album := normalize-space(string($track/album))
                                return
                                    <article class="track-card">
                                        <div>
                                            <h3><a href="{concat('index.html?mode=detail&amp;id=', $id)}">{if ($title != "") then $title else string($track/file/@original-name)}</a></h3>
                                            <p class="meta-line">{string-join(($artist, $album, $genre, normalize-space(string($track/year)))[. != ""], " · ")}</p>
                                            <p class="tag-line">{
                                                for $tag in $track/tags/tag return <span class="tag">{string($tag)}</span>
                                            }</p>
                                        </div>
                                        <div class="card-actions">
                                            <a class="btn btn-secondary small" href="{concat('index.html?mode=detail&amp;id=', $id)}">Openen</a>
                                        </div>
                                    </article>
                            }
                        </div>
                }
            </section>
};

declare function app:selected-track($id as xs:string?) as element(track)? {
    if ($id != "" and xmldb:collection-available($app:tracks-root)) then
        collection($app:tracks-root)/track[@id = $id][1]
    else ()
};

declare function app:detail($node as node(), $model as map(*)) as node()* {
    if (not($model?can-use-archive)) then
        <section class="panel"><p>Je hebt geen toegang tot deze track.</p></section>
    else
        let $track := app:selected-track($model?selected-id)
        return
            if (empty($track)) then
                <section class="panel"><p>Track niet gevonden.</p></section>
            else
                let $audio-file := string($track/file)
                let $src := app:track-uri($audio-file)
                return
                    <section class="panel detail-grid">
                        <div>
                            <span class="eyebrow">Track detail</span>
                            <h2>{string($track/title)}</h2>
                            <dl class="meta-grid">
                                <dt>Artiest</dt><dd>{string($track/artist)}</dd>
                                <dt>Jaar</dt><dd>{string($track/year)}</dd>
                                <dt>Album</dt><dd>{string($track/album)}</dd>
                                <dt>Genre</dt><dd>{string($track/genre)}</dd>
                                <dt>Bestand</dt><dd>{string($track/file/@original-name)}</dd>
                                <dt>Genormaliseerd</dt><dd>{string($track/file/@normalized-name)}</dd>
                                <dt>Geüpload door</dt><dd>{string($track/created-by)}</dd>
                                <dt>Aangemaakt</dt><dd>{string($track/created)}</dd>
                            </dl>
                            <div class="notes-block">
                                <h3>Notities</h3>
                                <p>{string($track/notes)}</p>
                            </div>
                            <div class="tag-line">{
                                for $tag in $track/tags/tag return <span class="tag">{string($tag)}</span>
                            }</div>
                        </div>
                        <div class="panel inset player-panel">
                            <h3>Afspelen</h3>
                            <audio controls="controls" preload="metadata" class="audio-player">
                                <source src="{$src}" type="{string($track/file/@mime-type)}"/>
                                Je browser ondersteunt de audio player niet.
                            </audio>
                            <p class="meta-line">Bron: <code>{$src}</code></p>
                        </div>
                    </section>
};

declare function app:admin-users() as xs:string* {
    let $group-users := if (sm:group-exists($app:users-group)) then sm:get-group-members($app:users-group) else ()
    let $reader-users := if (sm:group-exists($app:readers-group)) then sm:get-group-members($app:readers-group) else ()
    let $blocked := app:blocked-users()
    for $user in distinct-values(($group-users, $reader-users, $blocked))
    where normalize-space($user) != ""
    order by lower-case($user)
    return $user
};

declare function app:admin-panel($node as node(), $model as map(*)) as node()* {
    if (not($model?is-admin)) then
        <section class="panel"><p>Alleen Ron of een DBA-account mag gebruikers beheren.</p></section>
    else
        <section class="panel admin-stack">
            <div class="section-header">
                <h2>Administratie</h2>
                <p>Deze pagina is alleen zichtbaar voor Ron of een DBA-account. Hier kun je Band-App gebruikers toevoegen, rollen beheren (alleen lezen of uploaden), blokkeren, deblokkeren en indien nodig verwijderen.</p>
            </div>
            <div class="admin-grid">
                <div class="panel inset">
                    <h3>Nieuwe gebruiker toevoegen</h3>
                    <form method="post" action="index.html?mode=admin" class="form-grid admin-form" autocomplete="off">
                        <input type="hidden" name="action" value="create-user"/>
                        <label>
                            <span>Gebruikersnaam</span>
                            <input type="text" name="new-username" required="required"/>
                        </label>
                        <label>
                            <span>Wachtwoord</span>
                            <input type="password" name="new-password" required="required"/>
                        </label>
                        <label>
                            <span>Rol</span>
                            <select name="new-role">
                                <option value="upload">Uploaden en lezen</option>
                                <option value="read">Alleen lezen</option>
                            </select>
                        </label>
                        <label class="full">
                            <span>Volledige naam</span>
                            <input type="text" name="new-full-name"/>
                        </label>
                        <label class="full">
                            <span>Beschrijving</span>
                            <input type="text" name="new-description" value="Band-App gebruiker"/>
                        </label>
                        <div class="full actions">
                            <button class="btn btn-primary" type="submit">Gebruiker toevoegen</button>
                        </div>
                    </form>
                </div>
                <div class="panel inset">
                    <h3>Band-App gebruikers beheren</h3>
                    {
                        let $users := app:admin-users()
                        return if (empty($users)) then
                            <p>Er zijn nog geen Band-App gebruikers bekend.</p>
                        else
                            <div class="user-list">{
                                for $user in $users
                                let $groups := string-join(app:user-groups($user), ", ")
                                let $blocked := app:is-blocked-user($user)
                                return
                                    <div class="user-card">
                                        <div>
                                            <strong>{$user}</strong>
                                            <p class="meta-line">Rol/status: {app:user-status($user)}{if ($groups != "") then concat(' · Groepen: ', $groups) else ''}</p>
                                        </div>
                                        <div class="user-actions">
                                            {
                                                if ($user = $app:admin-user or $user = app:current-user()) then
                                                    <span class="tag">beschermd</span>
                                                else (
                                                    if (app:has-group($user, $app:readers-group)) then
                                                        <form method="post" action="index.html?mode=admin" class="inline-form">
                                                            <input type="hidden" name="action" value="set-role"/>
                                                            <input type="hidden" name="role-username" value="{$user}"/>
                                                            <input type="hidden" name="role-value" value="upload"/>
                                                            <button class="btn btn-secondary small" type="submit">Maak uploader</button>
                                                        </form>
                                                    else
                                                        <form method="post" action="index.html?mode=admin" class="inline-form">
                                                            <input type="hidden" name="action" value="set-role"/>
                                                            <input type="hidden" name="role-username" value="{$user}"/>
                                                            <input type="hidden" name="role-value" value="read"/>
                                                            <button class="btn btn-secondary small" type="submit">Maak lezer</button>
                                                        </form>,
                                                    if ($blocked) then
                                                        <form method="post" action="index.html?mode=admin" class="inline-form">
                                                            <input type="hidden" name="action" value="unblock-user"/>
                                                            <input type="hidden" name="unblock-username" value="{$user}"/>
                                                            <button class="btn btn-secondary small" type="submit">Deblokkeren</button>
                                                        </form>
                                                    else
                                                        <form method="post" action="index.html?mode=admin" class="inline-form">
                                                            <input type="hidden" name="action" value="block-user"/>
                                                            <input type="hidden" name="block-username" value="{$user}"/>
                                                            <button class="btn btn-secondary small" type="submit">Blokkeren</button>
                                                        </form>,
                                                    <form method="post" action="index.html?mode=admin" class="inline-form">
                                                        <input type="hidden" name="action" value="delete-user"/>
                                                        <input type="hidden" name="delete-username" value="{$user}"/>
                                                        <button class="btn btn-secondary small danger" type="submit">Verwijderen</button>
                                                    </form>
                                                )
                                            }
                                        </div>
                                    </div>
                            }</div>
                    }
                </div>
            </div>
        </section>
};

declare function app:main-content($node as node(), $model as map(*)) as node()* {
    let $mode := $model?mode
    return
        (
            app:page-menu($node, $model),
            app:security-banner($node, $model),
            app:flash-message($node, $model),
            if ($mode = "upload") then app:upload-form($node, $model)
            else if ($mode = "library") then app:library($node, $model)
            else if ($mode = "detail") then app:detail($node, $model)
            else if ($mode = "admin") then app:admin-panel($node, $model)
            else app:home($node, $model)
        )
};

declare function app:sidebar($node as node(), $model as map(*)) as node()* {
    <section class="panel sidebar-stack">
        <h2>Snelle acties</h2>
        <div class="sidebar-links">
            <a href="index.html">Start</a>
            <a href="index.html?mode=library">Bibliotheek</a>
            { if ($model?can-upload) then <a href="index.html?mode=upload">Upload</a> else () }
            { if ($model?is-admin) then <a href="index.html?mode=admin">Administratie</a> else () }
        </div>
        {
            if ($model?logged-in) then
                <form method="post" action="index.html" class="logout-form">
                    <input type="hidden" name="action" value="logout"/>
                    <button class="btn btn-secondary" type="submit">Uitloggen</button>
                </form>
            else ()
        }
        <div class="sidebar-note">
            <h3>Beveiliging</h3>
            <p>Login, upload en gebruikersbeheer worden in deze app alleen toegestaan via een beveiligde verbinding, behalve op localhost voor lokaal testen.</p>
            <p>Voor productie zet je eXist-db idealiter achter een reverse proxy met HTTPS of gebruik je Jetty op een HTTPS-poort.</p>
        </div>
    </section>
};
