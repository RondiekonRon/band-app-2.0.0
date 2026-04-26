xquery version "3.1";

declare namespace dispatch="http://exist.sourceforge.net/NS/exist";

declare variable $exist:path external;
declare variable $exist:resource external;
declare variable $exist:controller external;
declare variable $exist:prefix external;

if ($exist:path = "" or $exist:path = "/" or $exist:resource = "") then
    <dispatch:dispatch>
        <dispatch:redirect url="index.html"/>
    </dispatch:dispatch>
else if (ends-with($exist:resource, ".html")) then
    <dispatch:dispatch>
        <dispatch:set-header name="X-Frame-Options" value="SAMEORIGIN"/>
        <dispatch:set-header name="X-Content-Type-Options" value="nosniff"/>
        <dispatch:set-header name="Referrer-Policy" value="same-origin"/>
        <dispatch:set-header name="Cache-Control" value="no-store, no-cache, must-revalidate, max-age=0"/>
        <dispatch:set-header name="Content-Security-Policy" value="default-src 'self'; base-uri 'self'; object-src 'none'; frame-ancestors 'self'; img-src 'self' data:; media-src 'self' blob:; style-src 'self' 'unsafe-inline'; script-src 'self'; form-action 'self'"/>
        <dispatch:view>
            <dispatch:forward url="{$exist:controller}/modules/view.xql">
                <dispatch:set-attribute name="$exist:prefix" value="{$exist:prefix}"/>
                <dispatch:set-attribute name="$exist:controller" value="{$exist:controller}"/>
            </dispatch:forward>
        </dispatch:view>
    </dispatch:dispatch>
else
    <dispatch:dispatch>
        <dispatch:set-header name="X-Content-Type-Options" value="nosniff"/>
        <dispatch:cache-control cache="yes"/>
    </dispatch:dispatch>
