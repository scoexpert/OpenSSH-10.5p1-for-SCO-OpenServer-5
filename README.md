# OpenSSH 10.5p1 for SCO OpenServer 5

A current build of [OpenSSH](https://www.openssh.com/) **10.5p1** for **SCO
OpenServer 5.0.5, 5.0.6 and 5.0.7**. It replaces the `OpenSSH_4.3p2 / OpenSSL
0.9.7i` that SCO shipped in 2005, and modern clients connect to it with no
legacy options.

```
$ ssh -V
OpenSSH_10.5p1, OpenSSL 3.5.0 8 Apr 2025
```

* Post-quantum key exchange (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`)
* ed25519, ECDSA and RSA host and user keys, so existing keys keep working
* Password login against the SCO TCB, public-key login, `scp` and `sftp`
* Installs under `/usr/local` and runs alongside SCO's own sshd

## Why

The stock sshd on OpenServer needs every client to re-enable algorithms that
modern OpenSSH has disabled:

```
KexAlgorithms +diffie-hellman-group1-sha1,diffie-hellman-group-exchange-sha1
HostKeyAlgorithms +ssh-rsa,ssh-dss
PubkeyAcceptedAlgorithms +ssh-rsa
Ciphers +aes128-cbc,3des-cbc
MACs +hmac-sha1
```

That only works while clients still contain those algorithms. When they are
removed, access to the box goes with them. With this build, none of the above
is needed.

## Download

From [Releases](https://github.com/scoexpert/OpenSSH-10.5p1-for-SCO-OpenServer-5/releases):

| Asset | Use it if |
|---|---|
| **`openssh-10.5p1-sco-openssl.tar.gz`** | **Almost always.** RSA, ECDSA and ed25519. |
| `openssh-10.5p1-sco-minimal.tar.gz` | You want the smallest attack surface and can move every key to ed25519. See [The minimal build](#the-minimal-build). |

Both are statically linked and need nothing else installed: no OpenSSL, no
Perl.

## Install

You need [curl with TLS](https://github.com/scoexpert/curl-7.88.1-for-SCO-OpenServer-5)
to download it, or copy the tarball across some other way.

**On 5.0.5 and 5.0.6**, follow the
[OpenServer 5.0.5 guide](https://scoexpert.com/guides/openssh-sco-openserver-5-0-5/)
first. It covers the supplements, gzip and the PRNGD entropy daemon these
releases need. 5.0.7 already has all of them.

Then:

```sh
/etc/groupadd -g 201 sshd
/etc/useradd -u 201 -g 201 -d /var/empty -s /bin/false -c "sshd privsep" sshd
mkdir -p /var/empty && chown root:sys /var/empty && chmod 755 /var/empty

cd /tmp
/usr/local/bin/curl -LO https://github.com/scoexpert/OpenSSH-10.5p1-for-SCO-OpenServer-5/releases/download/v2.0.0/openssh-10.5p1-sco-openssl.tar.gz
cd / && gunzip -c /tmp/openssh-10.5p1-sco-openssl.tar.gz | /usr/bin/tar xf -

/usr/local/bin/ssh-keygen -A
/usr/local/sbin/sshd -f /usr/local/etc/sshd_config
```

Any free UID/GID will do for the `sshd` account.

**On a box still running SCO's own sshd, that last command will not start
anything.** The shipped `sshd_config` leaves `Port` commented out, so sshd
listens on 22, which `/etc/sshd` already holds. It fails to bind and exits.
Set `Port 2222` in `/usr/local/etc/sshd_config` first and follow
[INSTALL.md](INSTALL.md), which cuts over to 22 once the new daemon is proved.

## As a native package

The package route does all of the above for you, registers with Software
Manager and can be verified and removed with `custom`.

```sh
/usr/local/bin/curl -LO https://github.com/scoexpert/OpenSSH-10.5p1-for-SCO-OpenServer-5/releases/download/v2.1.0/openssh-10.5p1-vols.tar.gz
/bin/gunzip -c openssh-10.5p1-vols.tar.gz | /usr/bin/tar xf -
/etc/custom -i -z `pwd`/openssh-10.5p1-vols -p Scoexpert:OPENSSH
```

Its control script creates the `sshd` account and `/var/empty`, generates any
missing host keys with `ssh-keygen -A`, installs `/etc/init.d/openssh` with
its `S86`/`K85` links, copies `sshd_config` and `ssh_config` from the shipped
samples if they are not already there, and starts the daemon. It writes what
it did to **`/var/adm/openssh-ccs.log`**, which is where to look afterwards,
because `custom` is a full-screen application and a control script may not
print anything.

It deliberately does **not** start the daemon in three cases, and says so in
that log: when PRNGD is not running, since sshd takes all its entropy from
there; when something else already holds port 22, which on a box still running
SCO's own sshd means ours would fail to bind and exit; and when our sshd is
already running, where an upgrade only needs
`/etc/init.d/openssh restart` at a convenient moment.

`sshd_config` and `ssh_config` are copied into place rather than exported,
because an administrator edits them and `custom -v` would otherwise report
every edit as a discrepancy against the package. The samples stay as
`sshd_config.sample` and `ssh_config.sample`.

### Removing it

**The package refuses to remove itself from a session its own sshd is
serving**, and refuses before changing anything, so the component is left
whole and still working.

That is not over-caution. OpenSSH 10.x splits the daemon in two: the listener
execs `libexec/sshd-session` for every new connection, and that file belongs
to this component. A removal that politely left the daemon running would still
take it away, and the result is worse than a clean stop, because the socket
goes on accepting connections and then drops each one at
`kex_exchange_identification`. The daemon looks alive and nobody can log in.
On a box where this is the only sshd, that is a lockout recoverable only from
the console.

So remove it from the system console, or from a session that does not go
through it. `custom` reports the refusal, and the reason is in the log.

Removal keeps the host keys, the `sshd` account, `/var/empty` and the live
configuration: the keys are the machine's identity and losing them makes every
client report a changed key.

To start it at boot, install [`openssh.init`](openssh.init) as
`/etc/init.d/openssh` and link it into the run levels:

```sh
cp openssh.init /etc/init.d/openssh
chmod 755 /etc/init.d/openssh
chown root:sys /etc/init.d/openssh

ln -s /etc/init.d/openssh /etc/rc2.d/S86openssh
ln -s /etc/init.d/openssh /etc/rc0.d/K85openssh

ls -lL /etc/rc2.d/S86openssh      # must resolve, not dangle
```

Note the rename: the file is `openssh.init` here and `/etc/init.d/openssh` on
the box. Keep the `.init` suffix and both links dangle, which nothing reports.
The box comes up with no sshd of ours running and no error to say why, so the
`ls -lL` above is worth running.

S86 is required: it must start after PRNGD (`S85tcp` on 5.0.7).

**[INSTALL.md](INSTALL.md)** has the full procedure for a box already running
SCO's sshd: testing on a second port, cutting over to port 22, and rolling
back.

### Root login

Like all current OpenSSH, root cannot log in with a password by default. Add a
key to `/.ssh/authorized_keys` (root's home on OpenServer is `/`), or set
`PermitRootLogin yes` in `/usr/local/etc/sshd_config`.

## Two platform requirements

**`IPQoS none` must stay in `sshd_config`.** OpenServer's TCP stack mishandles
the DSCP values OpenSSH has set since 7.8, and transfers over about 8 KB are
silently truncated or the connection drops. The shipped config sets it; keep
it if you write your own.

**PRNGD must be running.** OpenServer has no `/dev/random` or `/dev/urandom`,
so sshd takes its entropy from the PRNGD socket at `/etc/egd-pool`. Without it,
sshd refuses every connection.

## Licensing on OpenServer

SCO's own sshd carries patches that register each session against the system's
user licence count. This build is unmodified upstream OpenSSH and does not
include them. Consider what that means for your licence before deploying on a
production machine.

## The minimal build

The minimal build is compiled `--without-openssl`, so it supports **ed25519
keys only**: no RSA or ECDSA host or user keys, and no DH/ECDH key exchange or
AES-GCM. That means:

* Clients need OpenSSH 6.5 (2014) or PuTTY 0.68 (2017) or later. The stock
  OpenSSH 4.3p2 on other OpenServer boxes cannot connect.
* Pinned RSA host keys in `known_hosts`, monitoring or backup jobs must be
  reissued.
* Older SSH libraries, such as Java's JSch, will fail.

It is no faster than the OpenSSL build.

## Building from source

`build.sh` runs natively on OpenServer, in a writable directory on a
filesystem with space (for example `/u1`):

```sh
CC=/usr/local/bin/gcc-3.4.6 ./build.sh              # with OpenSSL
CC=/usr/local/bin/gcc-3.4.6 ./build.sh --minimal    # ed25519 only
```

It needs:

* **A C99 compiler.** The stock GCC 2.95.3 is too old; this build uses
  GCC 3.4.6.
* **For the OpenSSL build only**,
  [OpenSSL 3.5.0](https://github.com/scoexpert/OpenSSL-3.5.0-for-SCO-OpenServer-5),
  which in turn needs
  [Perl 5.38.2](https://github.com/scoexpert/Perl-5.38.2-for-SCO-OpenServer-5)
  to build.
* **A way to fetch the tarball**: the curl build above, or copy it across.
  `build.sh` stops with instructions if the download fails.

It applies the patch, configures, and installs to `./install/`. The only
source change is an `S_ISSOCK` fallback, since OpenServer reports AF_UNIX
sockets as FIFOs.

If you build other OpenSSH versions: 7.8p1 and 7.9p1 do not compile with
`--with-prngd-socket` (a missing parenthesis in `entropy.c`), and every
version from 7.8 needs `IPQoS none` as above.

## See also

Other software for OpenServer 5 is listed at
[scoexpert.com](https://scoexpert.com/guides/sco-openserver-5-binaries/).

## Licence

The build script and patch are MIT, see [LICENSE](LICENSE). OpenSSH is under
its own licence, see `LICENCE` in the upstream tarball.
