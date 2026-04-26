xquery version "3.1";

declare namespace output="http://www.w3.org/2010/xslt-xquery-serialization";

import module namespace request="http://exist-db.org/xquery/request";
import module namespace templates="http://exist-db.org/xquery/html-templating";
import module namespace app="http://rondiekon.nl/app" at "app.xqm";

declare option output:method "html";
declare option output:html-version "5.0";
declare option output:media-type "text/html";

declare variable $lookup := function($functionName as xs:string, $arity as xs:integer) as function(*)? {
    function-lookup(xs:QName($functionName), $arity)
};

templates:apply(
    request:get-data(),
    $lookup,
    ()
)
