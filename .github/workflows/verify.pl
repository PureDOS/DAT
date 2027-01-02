#!/usr/bin/perl

#--------------------------------------------#
# dos-pure-dat verification script           #
# License: Public Domain (www.unlicense.org) #
#--------------------------------------------#

use strict;
use Digest::SHA qw(sha1_hex);
use MIME::Base64 qw(decode_base64);

our $datdir = (($0 =~ /(.*[\/\\])/)[0])."../..";

our ($errcount, $mname, $ingame) = (0, 0);
sub Err
{
	print STDERR substr($mname, length($datdir) + 1).":".int($_[1]).": error: ".($ingame ? "Game '$ingame': " : "").$_[0]."\n";
	$errcount++;
}

our (@files, %gamedb, $numxml, $numdosc);
opendir(DIR, "$datdir");                 push(@files, map { "$datdir/".$_                 } grep { /\.xml$/i  } readdir(DIR)); closedir(DIR);
opendir(DIR, "$datdir/dosc");            push(@files, map { "$datdir/dosc/".$_            } grep { /\.dosc$/i } readdir(DIR)); closedir(DIR);
opendir(DIR, "$datdir/unverified");      push(@files, map { "$datdir/unverified/".$_      } grep { /\.xml$/i  } readdir(DIR)); closedir(DIR);
opendir(DIR, "$datdir/unverified/dosc"); push(@files, map { "$datdir/unverified/dosc/".$_ } grep { /\.dosc$/i } readdir(DIR)); closedir(DIR);

foreach my $m (@files)
{
	$mname = $m;
	my $mcontents = do { open my $fh, '<:raw', $mname; local $/; <$fh> };
	if ($mname =~ /\.xml$/)
	{
		my ($dat, $i, $cut_r, $unverified) = ($mcontents, 0, (index($mcontents, "\r") == -1 ? 0 : 1), ($mname =~ /PureDOSDAT_Unverified/));
		my $XMLErr = sub { my ($ln, $p) = (1, -1); $ln++ while (($p = index($dat, "\n", $p+1)) >= 0 && $p < $i); Err($_[0], $ln); };
		while ($dat =~ /&(?!amp;|lt;|quot;|gt;|apos;)\w*/gm) { $i = $+[0]; $XMLErr->($& eq "&" ? "A lone '&' should be written in XML as &amp;" : "Unknown XML character entity '$&' (should be one of &amp;/&quot;/&apos;/&lt;/&gt;)"); $i = 0; }
		for (my ($iNext, $iEnd, $lastingame, $inheader, $inrom, $rommeta, $tab, $wanttab, $x, $y, $z, $g, @filearr) = (0, length($dat)); $i < $iEnd; $i = ($iNext == -1 ? $iEnd : $iNext + 1))
		{
			$iNext = index($dat, "\n", $i);
			for ($tab = 0, $wanttab = -1; vec($dat, $i, 8) == 9; $tab++, $i++) { }
			my $ln = substr($dat, $i, ($iNext == -1 ? $iEnd : ($iNext - $cut_r)) - $i);
			if ($ingame)
			{
				if (!$inrom && $ln =~ /^<rom name="([^\"]+)" size="(\d+)" crc="([0-9a-f]{8})" md5="([0-9a-f]{32})" sha1="([0-9a-f]{40})"(?: date="(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)"|)(?: data="([^\"]+)"|)(\/?)>$/ && $tab == ($wanttab = 2))
				{
					my ($fname, $fsize, $fcrc, $fmd5, $fsha1, $fyear,$fmon,$fday,$fhour,$fmin,$fsec, $fdata, $romslash) = ($1, int($2), $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13);
					$fname =~ s/\\|\&amp;|\&quot;|\&apos;|\&lt;|\&gt;|\&\#(\d+);/($&eq'\\'?'\/':$&eq'&amp;'?'&':$&eq'&quot;'?'"':$&eq'&apos;'?"'":$&eq'&lt;'?'<':$&eq'&gt;'?'>':pack("C",$1))/eg;
					if ($fname =~ /([\x7F-\xFF])/) { $XMLErr->("Bad character contained in file list (in '$fname')"); }
					if ($fsize > 0xFFFFFFFF) { $XMLErr->("Size of file '$fname' exceeds maximum of 4GB"); }
					if (index($fname, ".parent") >= 0)
					{
						if ($fsize) { $XMLErr->("Parent file '$fname' has size $fsize (should be 0)"); }
						if ($fmon) { $XMLErr->("Parent file '$fname' has a date (should not be set)"); }
						if (index(join(",", @filearr), ".parent") >= 0) { $XMLErr->("Game has multiple .parent files"); }
					}
					if (index($fname, ".savename") >= 0)
					{
						if ($fsize) { $XMLErr->("Savename file '$fname' has size $fsize (should be 0)"); }
						if ($fmon) { $XMLErr->("Savename file '$fname' has a date (should not be set)"); }
						if (index(join(",", @filearr), ".savename") >= 0) { $XMLErr->("Game has multiple .savename files"); }
					}
					if ($fdata && sha1_hex($fdata = decode_base64($fdata)) ne $fsha1)
					{
						$XMLErr->("Embedded data of '$fname' results in wrong file - Embedded: ".length($fdata)." bytes ".sha1_hex($fdata)." - Need: $fsize bytes $fsha1");
					}
					push(@filearr, "\"$fname\",$fsize,\"$fsha1\"");
					$inrom = ($romslash ? undef : $fname);
				}
				elsif ($inrom && $ln =~ /^<source type="([^\"]+)" frames="([^\"]+)"(?: pregap="([^\"]+)"|)(?: omitted_pregap="([^\"]+)"|) duration="([^\"]+)"(?: size="([^\"]+)" crc="([^\"]+)" md5="([^\"]+)" sha1="([^\"]+)" in_zeros="([^\"]+)" out_zeros="([^\"]+)" quality="([^\"]+)"|)(?: non_silence_pregap="([^\"]+)"|)\/>$/ && $tab == ($wanttab = 3))
				{
					my ($stype, $sframes, $spregap, $somittedpregap, $sduration, $ssize, $scrc, $smd5, $ssha1, $sinzeros, $soutzeros, $squality, $snonsilencepregap) = ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13);
					if (!$rommeta) { $rommeta = 'S'; } elsif (substr($rommeta, 0, 1) ne 'S') { $XMLErr->("Mixed child-tags in <rom> '$inrom'"); }
					$rommeta .= "#$stype#$sframes#$spregap#$somittedpregap#$sduration#$ssize#$scrc#$smd5#$ssha1#$sinzeros#$soutzeros#$squality#$snonsilencepregap";
				}
				elsif ($inrom && $ln =~ /^<track number="([^\"]+)" type="([^\"]+)" frames="([^\"]+)"(?: pregap="([^\"]+)"|)(?: omitted_pregap="([^\"]+)"|) duration="([^\"]+)" size="([^\"]+)" crc="([^\"]+)" md5="([^\"]+)" sha1="([^\"]+)"(?: in_zeros="([^\"]+)" out_zeros="([^\"]+)"|)(?: trimmed_crc="([^\"]+)"|)\/>$/ && $tab == ($wanttab = 3))
				{
					my ($tnumber, $ttype, $tframes, $tpregap, $tomittedpregap, $tduration, $tsize, $tcrc, $tmd5, $tsha1, $tinzeros, $toutzeros, $ttrimmedcrc) = ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13);
					if (!$rommeta) { $rommeta = 'T'; } elsif (substr($rommeta, 0, 1) ne 'T') { $XMLErr->("Mixed child-tags in <rom> '$inrom'"); }
					$rommeta .= "#$tnumber#$ttype#$tframes#$tpregap#$tomittedpregap#$tduration#$tsize#$tcrc#$tmd5#$tsha1#$tinzeros#$toutzeros#$ttrimmedcrc";
				}
				elsif ($inrom && $ln =~ /^<patch data="([^\"]+)" size="([^\"]+)" crc="([^\"]+)" md5="([^\"]+)" sha1="([^\"]+)"\/>$/ && $tab == ($wanttab = 3))
				{
					my ($pdata, $psize, $pcrc, $pmd5, $psha1) = ($1, $2, $3, $4, $5);
					if (!$rommeta) { $rommeta = 'P'; } elsif (substr($rommeta, 0, 1) ne 'P') { $XMLErr->("Mixed child-tags in <rom> '$inrom'"); }
					$rommeta .= "#$pdata#$psize#$pcrc#$pmd5#$psha1";
				}
				elsif ($inrom && $ln =~ /^<\/rom>$/ && $tab == ($wanttab = 2))
				{
					if ($rommeta) { $filearr[-1].= ",\"$rommeta\""; $rommeta = ''; }
					$inrom = 0;
				}
				elsif (!$inrom && $ln =~ /^<\/game>$/ && $tab == ($wanttab = 1))
				{
					my ($description, $year, $developer) = ($g->{description}, $g->{year}, $g->{developer});
					if (!$developer) { $XMLErr->("Missing <developer> element"); }
					if (!$year) { $XMLErr->("Missing <year> element"); }
					if (!$description) { $XMLErr->("Missing <description> element"); }
					elsif ($description =~ / - / && $description !~ /:/ && !$unverified) { } # reported with Err below
					elsif ($description =~ /, (The|An|A|Der|Die|Das|Le|La|Les|Il|Lo|Del)\b/ && !$unverified) { } # reported with Err below
					elsif (!$unverified) # too many errors in unverified
					{
						my $expectdesc = $ingame; $expectdesc =~ s/^(.*?), (The|An|A|Der|Die|Das|Le|La|Les|Il|Lo|Del)\b/\2 \1/; $expectdesc =~ s/\) \[([^\]]+)\]$/\)/;
						my $expectname = $description.' ('.$year.') ('.$developer.')'.($g->{variant}?' ('.$g->{variant}.')' : ''); $expectname =~ s/\: / - /;
						if ($expectdesc ne $expectname) { $XMLErr->("Game name doesn't match 'DESCRIPTION (YEAR) (DEVELOPER) (VARIANT)' template (expected '$expectname')"); }

						foreach my $f (@filearr) # test if matching CUE files can be generated
						{
							next unless $f =~ /^(\".*)\.cue\",\d+,"(\w+)"/i;
							my ($cuebase, $cuebaselen, $ofs, $cuesha1, $cue) = ($1, length($1), (rindex($1, '/') > 0 ? rindex($1, '/') + 1 : 1), $2, '');
							foreach my $tf (@filearr)
							{
								next if substr($tf, 0, $cuebaselen) ne $cuebase or $tf !~ / \(Track (\d+)\)\.(bin|ogg)\",(\d+),"\w+"(.*)$/;
								my ($tname, $tbin, $tnum, $tsize, $tmeta, $ttype, $tframes, $tpg, $tomitpg) = (substr($tf, $ofs, $+[2] - $ofs), ($2 eq 'bin'), $1, $3, $4);
								if ($tmeta =~ /^,\"S\#(\w+)\#(\d+)\#(\d*)\#(\d*)/) { ($ttype, $tframes, $tpg, $tomitpg) = ($1, $2, $3, $4); }
								$cue .= "FILE \"$tname\" ".($tbin ? 'BINARY' : 'MP3')."\r\n";
								$cue .= '  TRACK '.($tnum<10 ? '0' : '')."$tnum ".($tbin ? 'MODE'.((substr($ttype,4,1)|0)||1).'/'.($tframes ? ($tsize/$tframes)|0 : 2048) : 'AUDIO')."\r\n";
								if (!$tpg && !$tomitpg) # Data or audio track without pregap
									{ $cue .= "    INDEX 01 00:00:00\r\n"; }
								elsif ($tpg) # Audio track with included pregap use a pair of INDEX 00 and INDEX 01 tags
									{ $cue .= sprintf("    INDEX 00 00:00:00\r\n    INDEX 01 %02d:%02d:%02d\r\n", $tpg/4500|0, ($tpg/75|0)%60, $tpg%75); }
								else # Audio track with omitted pregap use PREGAP and INDEX 01 tags
									{ $cue .= sprintf("    PREGAP %02d:%02d:%02d\r\n    INDEX 01 00:00:00\r\n", $tomitpg/4500|0, ($tomitpg/75|0)%60, $tomitpg%75); }
							}
							my $gensha1 = sha1_hex($cue);
							if ($cue && $gensha1 ne $cuesha1) { $XMLErr->("CUE file $cuebase.cue\" with SHA1 $cuesha1 could not be generated correctly (generated CUE file has SHA1 $gensha1). Wrong track file order? Missing track meta data?\n\n    Generated CUE file:\n".("-"x100)."\n$cue\n".("-"x100)."\n"); }
						}
					}

					my $filars = join(",", @filearr);
					if (!$filars) { $XMLErr->("Not a single <rom> element"); }
					my $parent = $g->{parent};
					if    ($parent && index($filars, '"'.$parent.'.parent"') < 0) { $XMLErr->("Entry has a <parent> element but '".$parent.".parent' file is missing"); }
					elsif (!$parent && index($filars, '.parent"') >= 0)           { $XMLErr->("Entry has a .parent file but <parent> element is missing"); }
					if ($parent) { $XMLErr->("Parent '$parent' doesn't end with '.dosz'") unless $parent =~ s/\.dosz$//; push(@{$gamedb{$parent}->{children}}, $ingame); }

					$g->{files} = $filars || "-";
					($ingame, $g, @filearr) = (0);
				}
				elsif (!$inrom && $ln =~ /^<(description|year|comment|comment_dosc|developer|parent|variant)>([^<]+)<\/\1>$/ && $tab == ($wanttab = 2))
				{
					($x, $y) = ($1, $2);
					metafield:
					$XMLErr->("Multiple <$x> fields") if $g->{$x};
					$y =~ s/\&amp;|\&quot;|\&apos;|\&lt;|\&gt;|\&\#(\d+);/($&eq'&amp;'?'&':$&eq'&quot;'?'"':$&eq'&apos;'?"'":$&eq'&lt;'?'<':$&eq'&gt;'?'>':pack("C",$1))/eg;
					$g->{$x} = $y;
					if ($x eq 'description')
					{
						if ($y =~ / - / && $y !~ /:/ && !$unverified) { $XMLErr->("In the <description> tag ('$y') the first occurence of ' - ' should be changed to ': '"); }
						if ($y =~ /, (The|An|A|Der|Die|Das|Le|La|Les|Il|Lo|Del)\b/ && !$unverified) { $XMLErr->("In the <description> tag ('$y') the common article '$1' should be at the beginning not like ', $1'");  }
					}
				}
				elsif (!$inrom && $ln eq "<comment>"      && $tab == ($wanttab = 2)) { my $j = index($dat, "</", $iNext); if (substr($dat, $j, 10) ne "</comment>"     ) { $XMLErr->("Bad <comment> tag");      next; } ($x, $y) = ("comment",      substr($dat, $iNext+1, $j-$iNext-1)); $iNext = $j + 10 + $cut_r; goto metafield; }
				elsif (!$inrom && $ln eq "<comment_dosc>" && $tab == ($wanttab = 2)) { my $j = index($dat, "</", $iNext); if (substr($dat, $j, 15) ne "</comment_dosc>") { $XMLErr->("Bad <comment_desc> tag"); next; } ($x, $y) = ("comment_dosc", substr($dat, $iNext+1, $j-$iNext-1)); $iNext = $j + 15 + $cut_r; goto metafield; }
				elsif (!$inrom && $ln =~ /^<link type="([^\"]+)"(?: name="([^\"]+)"|)>([^<]+)<\/link>$/ && $tab == ($wanttab = 2))
				{
					($x, $y, $z) = ($1, $2, $3);
					metalink:
					$z =~ s/\&amp;|\&quot;|\&apos;|\&lt;|\&gt;|\&\#(\d+);/($&eq'&amp;'?'&':$&eq'&quot;'?'"':$&eq'&apos;'?"'":$&eq'&lt;'?'<':$&eq'&gt;'?'>':pack("C",$1))/eg;
					$z =~ s/\"/\\\"/g;
				}
				elsif (!$inrom && $ln =~ /^<media_link>([^<]+)<\/media_link>$/ && $unverified && $tab == ($wanttab = 2)) { ($x, $y, $z) = ("media", "", $1); goto metalink; }
				else { goto xmlerr; }
			}
			elsif ($ln =~ /^<game name="([^\"]+)\.(dosz|dosx|chd)">$/ && $inheader != 1 && $tab == ($wanttab = 1))
			{
				($ingame, @filearr) = ($1);
				$ingame =~ s/\&amp;|\&quot;|\&apos;|\&lt;|\&gt;|\&\#(\d+);/($&eq'&amp;'?'&':$&eq'&quot;'?'"':$&eq'&apos;'?"'":$&eq'&lt;'?'<':$&eq'&gt;'?'>':pack("C",$1))/eg;
				$g = $gamedb{$ingame} || ($gamedb{$ingame} = {});
				if (index($ingame, "\"")   != -1) { $XMLErr->("Double quote contained in game name"); }
				if (index($ingame, "\\")   != -1) { $XMLErr->("Backslash contained in game name"); }
				if (index($ingame, "/")    != -1) { $XMLErr->("Slash contained in game name"); }
				if ($ingame =~ /([\x7F-\xFF])/)   { $XMLErr->("Bad character contained in game name"); }
				if ($ingame =~ /^(The|An|A) /i)   { $XMLErr->("Game name starts with a common article '$1' (should be '... ,$1')"); }
				if ($ingame =~ /:/)               { $XMLErr->("Game name contains a colon"); }
				if ($ingame =~ /~/)               { $XMLErr->("Game name contains a tilde"); }
				if ($g->{files})                  { $XMLErr->("Game entry defined multiple times"); $g = $gamedb{$ingame} = {}; }
				if ($2 ne "dosz") { $g->{ext} = $2; }
				$g->{xml} = $mname;
				if ($lastingame && ("\L$lastingame" cmp "\L$ingame") > 0) { $XMLErr->("Wrongly sorted after '$lastingame'"); }
				$lastingame = $ingame;
			}
			elsif ($inheader == 1)
			{
				if ($ln eq "</header>" && $tab == ($wanttab = 1)) { $inheader = 2; }
				elsif ($ln =~ /^<(name|description|version|date|author|homepage|url)>([^<]+)<\/\1>$/ && $tab == ($wanttab = 2)) { }
				else { goto xmlerr; }
			}
			elsif ($ln eq "<header>" && !$inheader && $tab == ($wanttab = 1)) { $inheader = 1; }
			elsif ($ln eq '<datafile>' && $tab == ($wanttab = 0)) {}
			elsif ($ln eq '</datafile>' && $tab == ($wanttab = 0)) { $inheader = 0; }
			elsif ($ln eq '<?xml version="1.0"?>' && $tab == ($wanttab = 0)) {}
			elsif ($ln eq '<!DOCTYPE datafile PUBLIC "-//Logiqx//DTD ROM Management Datafile//EN" "http://www.logiqx.com/Dats/datafile.dtd">' && $tab == ($wanttab = 0)) {}
			else
			{
				xmlerr:
				my $errparent = ($inrom ? "rom" : $ingame ? "game" : $inheader == 1 ? "header" : 0);
				my $errin = ($errparent ? "inside <$errparent>..</$errparent> element" : "outside of <game> element");
				if ($ln eq '') { $XMLErr->("Unexpected empty line $errin"); }
				elsif ($wanttab != -1) { $XMLErr->("Expected exactly $wanttab TABs at the beginning of the line but got $tab instead\n".("\t"x$tab).$ln); }
				elsif ($ln =~ /^[^<]{1,10}</) { my $indnt = substr($dat, $i - $tab, $tab).substr($&,0,-1); $indnt =~ s/ /<SPACE>/g; $indnt =~ s/\t/<TAB>/g; $XMLErr->("Line begins with [$indnt], it should only consist of <TAB> characters\n".("\t"x$tab).$ln); }
				else { $XMLErr->("Unknown line $errin (check for proper opening '<' and closing tags '>', tag ends '/', spelling and field order)\n".("\t"x$tab).$ln); }
			}
		}
		$numxml++;
	}
	elsif ($mname =~ /([^\/]*)\.dosc$/)
	{
		$ingame = $1;
		if ($gamedb{$ingame}->{dosc}) { Err("DOSC file with same name exists multiple times"); }
		$gamedb{$ingame}->{dosc} = $mname;
		$numdosc++;
	}
	$ingame = undef;
	$mname = undef;
}

foreach $ingame (keys %gamedb)
{
	my $g = $gamedb{$ingame};
	$mname = $g->{xml} || $g->{dosc};
	if ($g->{parent} && !$gamedb{substr($g->{parent}, 0, -5)}->{files}) { Err("Game references non existing parent '$g->{parent}'"); }
	if    ($g->{files})    { }
	elsif ($g->{dosc})     { Err("Lone DOSC without an actual <game> entry existing in the XML"); }
	elsif ($g->{children}) { } # logged above from the child #Err("Game referred via <parent> tag which doesn't exist"); }
	else                   { Err("Unknown error, file list missing"); }
}

print "".($errcount ? "\n" : "")."Finished checking $numxml DAT XMLs and $numdosc DOSC files\n";
exit($errcount ? 1 : 0);
