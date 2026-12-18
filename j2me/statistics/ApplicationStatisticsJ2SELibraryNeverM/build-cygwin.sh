#!/usr/bin/env bash

# Own converter and runtime (2026-12): the Never files now come from the Never converter's own XSL (converter/never),
# not from the Goose output translated as said below, and the runtime class files in worknever J2SEForNeverLibraryNeverM are
# Never source (the Goose route that first made them is retired: planned_language_build/never/retired_goose_route).
# A rerun of the retired route (ownconv b38) differs from the live runtime: java/lang/Float.nev differs, java/io/File.nev,
# FileInputStream.nev, FileOutputStream.nev and java/lang/Runtime.nev are live only (retired_goose_route/LIVE_RUNTIME_DIFFERS.txt).
# Checks the Never files the Never converter generated. The files were once the Goose converter's output translated to Never,
# so a project is one program like Goose: the runtime (allbinary_never_prims.nev, allbinary_java.nev and the class files),
# the Never of the dependencies (META-INF/never/src of their jars) and this project are one tree (NeverProgramGenerator
# reads the folders in that order, a later file replacing an earlier one of the same path, as a cp -R of them would;
# nothing is copied or deleted) and NeverProgramGenerator writes jprogram.nev (the extern functions and arrays of the
# prims, class id constants, every global, the rest of the prims, every file, method dispatchers, field accessors, jisa,
# jclassname, the entry main running every static initializer, and stubs for members of classes of dependencies Maven
# does not add, which are reported). The check:
# - NeverProgramGenerator: a missing class, an unresolved member (method, field, inherited or unqualified name), a
#   function no file and no prims define, or a function defined twice fails,
# - never (the never-lang compiler and virtual machine, built in WSL Ubuntu) parses and type checks the whole program,
#   every function also the ones nothing calls (an unknown name, a wrong argument count or type, a long where a bool is
#   wanted ... fail; a conversion warning in generated code fails too), then
# - the program runs: every static initializer (an exception nothing caught, a virtual machine error or the runtime's out
#   of memory fails; main prints "Never program initialized" at the end). Tier 3 (-clinits): every static initializer of
#   the program runs; one that leaves a Java exception is reported ("Never static initializer X left exception E") and
#   reset, and the final "Never static initializers run: N (K left an exception)" line is required (never.log).
# - Never integration s1 (2026-12-13, Sunder s1 / Wave s1 / ASM / C3 / Teal check standard): the generator prints "Never
#   static initializers to run: N" and a key line with a random key per generation; the last two non-empty lines of the
#   run (CR stripped, copied back by never_wsl_check.sh) must be exactly that key line and "Never static initializers run:
#   N (K left an exception)" with K = the exception reports printed (a fake count line printed by converted code, a crash,
#   a timeout, a nonzero exit or System.exit in an initializer fails). The generator's exit status is checked, no retries,
#   no sed/awk.
# never runs in WSL (wsl.exe -d Ubuntu-26.04, never_wsl_check.sh; on fudd1 by default, see NEVER_WSL_HOST); the generator
# runs here (Windows Java).
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
# The never executable inside WSL (a Linux path, used as it is)
compiler="$6"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/never/NeverProgramGenerator.java"
wsl_check="/mnt/g/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/never/never_wsl_check.sh"
wsl="/cygdrive/c/Windows/System32/wsl.exe"
distribution="${NEVER_WSL_DISTRIBUTION:-Ubuntu-26.04}"
# Never Tier 2 filterfix (2026-12-17, Mojo s4 / Hack s1 / Kit filterfix pattern): WSL runs on the remote Windows PC fudd1 (this
# computer has no WSL). NEVER_WSL_HOST (default fudd1) selects the transport of the same WSL call: never_wsl_remote.sh
# (NEVER_WSL_REMOTE overrides) copies the WSL half and the inputs to fudd1 C:/allbinary_remote/never/... with scp, runs the call
# there through ssh + wsl.exe and copies never.log and run.out back, with the remote exit status (a lost connection or an
# unreachable host fails); NEVER_WSL_HOST=local runs this computer's wsl.exe as before
wsl_host="${NEVER_WSL_HOST:-fudd1}"
wsl_remote="$(cygpath -u "${NEVER_WSL_REMOTE:-G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/never/never_wsl_remote.sh}")"

if [ ! -d "$source_dir" ]; then
    echo "No Never sources: $source_dir"
    exit 0
fi

mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$object_dir"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
echo "Never files: $(find "$source_dir" -type f -name '*.nev' | wc -l)"

# The folders of the program in order (a later folder's file replaces an earlier one's of the same path)
folders=("$(cygpath -m "$runtime_dir")")
if [ -d "$dependency_dir/src" ]; then
    folders+=("$(cygpath -m "$dependency_dir/src")")
fi
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# functions (a superset satisfies code written against the smaller one), as for Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $list, $modules_windows) = @ARGV;
        open(LIST, ">", $list) or die "can not write $list";
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /\.nev$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            while (my $line = <$in>) { $count++ if $line =~ /^func /; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "Never duplicate file $relative: using $best (of @list)\n";
            print LIST "$relative\t$modules_windows/$best/$relative\n";
        }
        close(LIST);
    ' "$dependency_dir/modules" "$object_dir/duplicates.txt" "$(cygpath -m "$dependency_dir/modules")"
    folders+=("-filelist=$(cygpath -m "$object_dir/duplicates.txt")")
fi
folders+=("$(cygpath -m "$source_dir")")

# Never integration s1 (Sunder s1 / Wave s1 / ASM s1 / C3 / Teal check standard): the generator's exit status is its own (not
# a pipe stage's), its output CR-stripped; it prints "Never static initializers to run: N" and "Never static initializers
# key: R" (R random per generation)
: > "$object_dir/generator.out"
java -Xmx2g "$generator" "-program=$(cygpath -m "$object_dir/jprogram.nev")" -clinits "${folders[@]}" > "$object_dir/generator.out" 2>&1
generator_status=$?
generated="$(tr -d '\r' < "$object_dir/generator.out")"
if [ "$generator_status" != "0" ]; then
    echo "$generated" | tail -40
    echo "Never generator failed: exit $generator_status"
    echo "Never build failed: $artifact" >&2
    exit 1
fi
echo "$generated" | grep -v '^Never program: same name interface'
to_run="$(echo "$generated" | grep -E '^Never static initializers to run: [0-9]+$' | grep -o -E '[0-9]+$')"
key_line="$(echo "$generated" | grep -E '^Never static initializers key: [0-9a-f]+$' | head -1)"
if [ -z "$to_run" ] || [ -z "$key_line" ]; then
    echo "Never generator printed no to-run/key line"
    echo "Never build failed: $artifact" >&2
    exit 1
fi
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^# j(class|interface) [A-Za-z0-9_]+" "$object_dir/jprogram.nev" | grep -o -E '[A-Za-z0-9_]+$' | sort -u > "$object_dir/defined.txt"

# never in WSL: the object dir as a WSL path (G:/x -> /mnt/g/x)
windows_object_dir="$(cygpath -m "$object_dir")"
drive="$(echo "${windows_object_dir:0:1}" | tr 'A-Z' 'a-z')"
wsl_object_dir="/mnt/$drive${windows_object_dir:2}"
# NEVER_RUN_TIMEOUT (seconds, default 300 in the WSL half) reaches WSL through WSLENV when it is set
if [ -n "${NEVER_RUN_TIMEOUT:-}" ]; then
    export WSLENV="NEVER_RUN_TIMEOUT/u${WSLENV:+:$WSLENV}"
fi
# The run output the WSL half copies back (emptied first: an old one never counts)
: > "$object_dir/run.out"
# A bounded wait: a WSL that stops answering (its VM restarted) fails the module instead of blocking the build
if [ "$wsl_host" = "local" ]; then
    timeout -k 30 "${NEVER_WSL_TIMEOUT:-900}" "$wsl" -d "$distribution" -- bash "$wsl_check" "$wsl_object_dir" "$artifact" "$compiler" "${compiler_flags[@]}" > "$object_dir/wsl.out" 2>&1
    status=$?
else
    timeout -k 30 "${NEVER_WSL_TIMEOUT:-900}" bash "$wsl_remote" "$distribution" "$wsl_check" "$wsl_object_dir" "$artifact" "$compiler" "${compiler_flags[@]}" < /dev/null > "$object_dir/wsl.out" 2>&1
    status=$?
fi
tr -d '\000' < "$object_dir/wsl.out" | tr -d '\r' | grep -v -i -E 'hyper-v|mirrored|dns tunn|^wsl:|Falling back to NAT'
errors=0
if [ "$status" != "0" ]; then
    errors=$((errors + 1))
else
    # The last two non-empty run lines (CR stripped) must be exactly this generation's key line and
    # "Never static initializers run: N (K left an exception)" with the generator's N and K = the exception reports printed
    tr -d '\r' < "$object_dir/run.out" | grep -v -E '^[[:space:]]*$' > "$object_dir/run.lines"
    reports="$(grep -c -E '^Never static initializer .* left exception ' "$object_dir/run.lines")"
    last_line="$(tail -1 "$object_dir/run.lines")"
    before_last="$(tail -2 "$object_dir/run.lines" | head -1)"
    expected="Never static initializers run: $to_run ($reports left an exception)"
    if [ "$(wc -l < "$object_dir/run.lines")" -lt 2 ]; then
        echo "Never the run printed fewer than two lines"
        errors=$((errors + 1))
    elif [ "$last_line" != "$expected" ]; then
        echo "Never the last run line is not \"$expected\": \"$last_line\""
        errors=$((errors + 1))
    elif [ "$before_last" != "$key_line" ]; then
        echo "Never the line before the count line is not this build's key line: \"$before_last\""
        errors=$((errors + 1))
    else
        echo "Never run checked: $to_run static initializers, $reports left an exception, key line ok"
    fi
fi
# A class no file of the program defines (an optional dependency of a dependency or a Java library class the runtime
# does not have), a member the program does not have, or a function defined twice: the module fails, so the dependency is
# added or the converter is fixed
stubbed="$(echo "$generated" | grep -c -E '^Never (missing class|unresolved|duplicate):')"
errors=$((errors + stubbed))
if [ "$errors" = "0" ]; then
    echo "Never compiled: $artifact"
    exit 0
fi
echo "Never errors: $errors (never/run exit $status, generator findings $stubbed)"
echo "Never build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
