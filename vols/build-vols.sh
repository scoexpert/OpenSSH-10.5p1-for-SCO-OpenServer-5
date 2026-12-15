#!/bin/sh
#
# Build the OpenSSH VOLs distribution, the native package that
# custom -i -z installs.
#
# Run on the SCO build server, where CDMT lives. Needs mkvol.sh from
# /user2/sco/sco-vols/bin and the prebuilt tarball.
#
# This package is not like the other ports' packages, for two reasons.
#
# It is staged with EXACT modes and ownership (mkvol.sh -M), not normalised,
# because libexec/ssh-keysign is setuid root, mode 4711, and hostbased
# authentication needs it. Normalising would chmod it 0755, which installs and
# runs perfectly well and silently disarms the feature. chown clears the setuid
# bit too, so ownership is set before the mode, never after.
#
# And it carries a control script (mkvol.sh -s), because an sshd needs rather
# more than files in place: a privilege separation account, host keys that must
# be generated on the box, an init script under /etc/init.d with its rc links,
# and a daemon started only when that can succeed. See packaging/ccs.

set -e

# Root's umask on the build box is 0077, and a non-login shell never reads
# /etc/profile, where SCO sets it to 022. Anything built and tarred here comes
# out unreadable to every user but root unless this is set.
umask 022

VERSION=10.5p1
CODE=OPENSSH
VENDOR=Scoexpert
DESC="OpenSSH 10.5p1, modern ssh and sshd"

SRCTAR=${SRCTAR:-/u1/openssh-vols/openssh-10.5p1-sco.tar.gz}
STAGE=${STAGE:-/u1/openssh-vols/stage}
OUT=${OUT:-/u1/vols/$CODE}
MKVOL=${MKVOL:-/u1/mkvol.sh}
INIT=${INIT:-/u1/openssh-vols/openssh.init}
CCS=${CCS:-/u1/openssh-vols/ccs}

for f in "$SRCTAR" "$MKVOL" "$INIT" "$CCS"; do
	[ -r "$f" ] || { echo "build-vols.sh: missing $f" >&2; exit 2; }
done

rm -rf "$STAGE"
mkdir -p "$STAGE"

# The tarball is rooted at ./usr/local; the component root is the contents of
# usr/local, so that bin/ssh exports to /usr/local/bin/ssh.
( cd "$STAGE" && gunzip -c "$SRCTAR" | tar xf - )
[ -d "$STAGE/usr/local/bin" ] || { echo "build-vols.sh: unexpected tarball layout" >&2; exit 2; }
mv "$STAGE/usr/local" "$STAGE/tree"
rm -rf "$STAGE/usr"
TREE="$STAGE/tree"

# openssh.init ships inside the component and the control script copies it to
# /etc/init.d/openssh. It is renamed on the box, so it keeps the .init suffix
# here to make clear it is not itself an init script in place.
cp "$INIT" "$TREE/etc/openssh.init"

# sshd_config and ssh_config ship as samples, and the control script copies
# them into place only if there is nothing there already. They must not be
# exported files: an administrator edits them, and custom would then report
# every edit as a discrepancy against the package.
for c in sshd_config ssh_config; do
	if [ -f "$TREE/etc/$c" ]; then
		mv "$TREE/etc/$c" "$TREE/etc/$c.sample"
	fi
done

# Modes and ownership, in this order. chown first, because it clears setuid.
chown -R bin "$TREE"
chgrp -R bin "$TREE"
find "$TREE" -type d -exec chmod 0755 {} +
find "$TREE" -type f -perm -u+x -exec chmod 0755 {} +
find "$TREE" -type f ! -perm -u+x -exec chmod 0644 {} +

# ssh-keysign is the exception the whole -M business exists for: setuid root,
# group bin, 4711, exactly as upstream installs it.
if [ -f "$TREE/libexec/ssh-keysign" ]; then
	chown root "$TREE/libexec/ssh-keysign"
	chmod 4711 "$TREE/libexec/ssh-keysign"
else
	echo "build-vols.sh: libexec/ssh-keysign is missing" >&2
	exit 2
fi

# Self-check: the one thing that must not be wrong.
case "`ls -l \"$TREE/libexec/ssh-keysign\" | cut -c1-10`" in
-rws*) ;;
*) echo "build-vols.sh: ssh-keysign lost its setuid bit during staging" >&2; exit 2 ;;
esac

# Exports. Everything executable, the man pages, moduli (sshd reads it at that
# exact compiled-in path), the init script and the two samples. NOT the live
# configs, which the control script creates, and not sshd.pid.
EXPORTS=/tmp/openssh-vols-exports.$$
: > "$EXPORTS"
( cd "$TREE" && find ./bin ./sbin ./libexec -type f -print ) >> "$EXPORTS"
( cd "$TREE" && find ./share/man -type f -print ) >> "$EXPORTS"
for f in ./etc/moduli ./etc/openssh.init ./etc/sshd_config.sample ./etc/ssh_config.sample; do
	[ -f "$TREE/$f" ] && echo "$f" >> "$EXPORTS"
done
sort -o "$EXPORTS" "$EXPORTS"

rm -rf "$OUT"
mkdir -p "$OUT"

/bin/sh "$MKVOL" -c "$CODE" -V "$VERSION" -v "$VENDOR" -t "$TREE" \
	-d "$DESC" -e "$EXPORTS" -o "$OUT" -M -s "$CCS"

rm -f "$EXPORTS"

echo "built: $OUT/archives/TAPE"
ls -l "$OUT/archives/TAPE" 2>/dev/null
