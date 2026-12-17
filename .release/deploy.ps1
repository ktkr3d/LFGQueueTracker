$ADDONNAME = "OnUseGear"
$REPOSDIR = "C:\repos\"
$ADDONDIR = "C:\Program Files (x86)\World of Warcraft\_retail_\Interface\AddOns\"
$SOURCEDIR = $REPOSDIR + $ADDONNAME
$DESTINATIONDIR = $ADDONDIR + $ADDONNAME

$exts = "lua", "toc", "xml", "md"
foreach ($e in $exts) {
	Copy-Item ($SOURCEDIR + "\*." + $e) $DESTINATIONDIR -Force
}
