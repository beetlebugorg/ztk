// Command ztk-sdk gets the SDK of libztk for the Go binding, with no ztk
// program (ztk#1854):
//
//	go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk@latest install
//
// The SDK is the runtime sdk-TARGET of the release of ztk: a zip with
// lib/ (libtcl8.6 and libtk8.6 of ztk), include/, ztk.pc, rust/, and the
// licenses. install downloads the manifest of the release, checks its
// Ed25519 signature with the key of the releases (the same key as
// src/bundle/runtime-key.txt), checks the SHA-256 of the zip, and unpacks
// it into the cache of the user, where `ztk sdk install` puts it too.
// The version is the one of the Go module of the binding, or -version.
//
// The binding links through pkg-config (`#cgo pkg-config: ztk`). install
// copies this program into the SDK and sets `go env -w PKG_CONFIG` to
// it, so a later `go build` needs no other step: this program answers
// for the package ztk from the ztk.pc of its SDK, and runs the real
// pkg-config for any other package. `go env -u PKG_CONFIG` removes it.
//
//	ztk-sdk install [-version V]   download, check, and install the SDK
//	ztk-sdk path [-version V]      the folder of the SDK
//	ztk-sdk env [-version V] [-shell sh|pwsh]
//	                               the lines of the shell for cc and cargo
//
// ZTK_RUNTIME_URL gives another folder of the release, such as a mirror;
// the signature still checks.
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"archive/zip"
	"bytes"
	"compress/gzip"
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"strings"
)

// The module of the binding, whose version gives the version of the SDK.
const module = "github.com/beetlebugorg/ztk/bindings/go"

// The command of this program in a message.
const self = "go run " + module + "/cmd/ztk-sdk@latest"

// The Ed25519 public key of the manifests of the releases, in hex: the
// same as src/bundle/runtime-key.txt (a test compares them).
const publicKey = "16324a5faddaffa1f7d857d826dbe737f439ccd3ae22ac27688cd0c5a8628f9e"

// The largest zip of an SDK.
const maxSize = 256 << 20

const usage = `usage: ztk-sdk install [-version V]
       ztk-sdk path [-version V]
       ztk-sdk env [-version V] [-shell sh|pwsh]

The SDK of libztk links a Go program with ztk. install downloads the SDK
of the version of the Go module of ztk from the release on GitHub, checks
the signature of the release and the SHA-256 of the SDK, keeps it in the
cache of the user, and sets go env PKG_CONFIG so that go build finds it.

  go get github.com/beetlebugorg/ztk/bindings/go
  go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk@latest install
  go build

More: https://beetlebug.org/ztk/zig-api/
`

func main() {
	args := os.Args[1:]
	// cgo runs PKG_CONFIG with flags: --cflags -- ztk.
	if len(args) > 0 && strings.HasPrefix(args[0], "--") {
		os.Exit(pkgConfig(args))
	}
	if len(args) == 0 || args[0] == "-h" || args[0] == "--help" || args[0] == "help" {
		fmt.Fprint(os.Stderr, usage)
		if len(args) == 0 {
			os.Exit(2)
		}
		return
	}
	fs := flag.NewFlagSet("ztk-sdk "+args[0], flag.ExitOnError)
	version := fs.String("version", "", "the version of ztk, such as 1.0.0-beta.16")
	shell := fs.String("shell", "sh", "the shell of env: sh or pwsh")
	fs.Usage = func() { fmt.Fprint(os.Stderr, usage) }
	fs.Parse(args[1:])
	if fs.NArg() > 0 {
		fs.Usage()
		os.Exit(2)
	}
	if err := run(args[0], *version, *shell); err != nil {
		fmt.Fprintf(os.Stderr, "ztk-sdk: %v\n", err)
		os.Exit(1)
	}
}

func run(cmd, version, shell string) error {
	if cmd != "install" && cmd != "path" && cmd != "env" {
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	if version == "" {
		version = moduleVersion()
	}
	if version == "" {
		return errors.New("no version of the Go module of ztk: run it as `" + self + " " + cmd + "`, or give -version")
	}
	version = strings.TrimPrefix(version, "v")
	dir, err := sdkDir(version)
	if err != nil {
		return err
	}
	installed := exists(filepath.Join(dir, "ztk.pc"))
	switch cmd {
	case "path":
		if !installed {
			return fmt.Errorf("the SDK of ztk %s is not installed: run `%s install`", version, self)
		}
		fmt.Println(dir)
	case "env":
		if !installed {
			return fmt.Errorf("the SDK of ztk %s is not installed: run `%s install`", version, self)
		}
		return printEnv(dir, shell)
	case "install":
		if installed {
			fmt.Printf("The SDK of ztk %s is in %s.\n", version, dir)
		} else {
			if err := install(version, dir); err != nil {
				return err
			}
			fmt.Printf("Installed the SDK of ztk %s in %s.\n", version, dir)
		}
		return usePkgConfig(dir)
	}
	return nil
}

// moduleVersion is the version of the module of the binding: the main
// module of `go run ...@V`, or a dependency of the module of the user.
func moduleVersion() string {
	info, ok := debug.ReadBuildInfo()
	if !ok {
		return ""
	}
	if info.Main.Path == module && strings.HasPrefix(info.Main.Version, "v") {
		return info.Main.Version
	}
	for _, d := range info.Deps {
		if d.Path == module && strings.HasPrefix(d.Version, "v") && !strings.HasPrefix(d.Version, "v0.0.0-") {
			return d.Version
		}
	}
	return ""
}

// target is the name of this computer in the release: x86_64-linux.
func target() (string, error) {
	arch := map[string]string{"amd64": "x86_64", "arm64": "aarch64"}[runtime.GOARCH]
	os := map[string]string{"linux": "linux", "darwin": "macos", "windows": "windows"}[runtime.GOOS]
	if arch == "" || os == "" || (os == "windows" && arch != "x86_64") {
		return "", fmt.Errorf("the release has no SDK for %s/%s", runtime.GOOS, runtime.GOARCH)
	}
	return arch + "-" + os, nil
}

// cacheBase is the folder of the runtimes of ztk in the cache of the
// user, as src/bundle/runtimes.zig gives it.
func cacheBase() (string, error) {
	switch runtime.GOOS {
	case "windows":
		if d := os.Getenv("LOCALAPPDATA"); d != "" {
			return filepath.Join(d, "ztk", "runtime"), nil
		}
	case "darwin":
		if h := os.Getenv("HOME"); h != "" {
			return filepath.Join(h, "Library", "Caches", "ztk", "runtime"), nil
		}
	default:
		if x := os.Getenv("XDG_CACHE_HOME"); x != "" {
			return filepath.Join(x, "ztk", "runtime"), nil
		}
		if h := os.Getenv("HOME"); h != "" {
			return filepath.Join(h, ".cache", "ztk", "runtime"), nil
		}
	}
	return "", errors.New("no folder for the cache of the user")
}

func sdkDir(version string) (string, error) {
	base, err := cacheBase()
	if err != nil {
		return "", err
	}
	t, err := target()
	if err != nil {
		return "", err
	}
	return filepath.Join(base, version, "sdk-"+t), nil
}

func exists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}

type entry struct {
	Target string `json:"target"`
	File   string `json:"file"`
	Asset  string `json:"asset"`
	Size   int64  `json:"size"`
	Sha256 string `json:"sha256"`
}

type manifest struct {
	Version  string  `json:"version"`
	Runtimes []entry `json:"runtimes"`
}

func get(url string, limit int64) ([]byte, error) {
	resp, err := http.Get(url)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%s: %s", url, resp.Status)
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if err != nil {
		return nil, err
	}
	if int64(len(b)) > limit {
		return nil, fmt.Errorf("%s: larger than %d bytes", url, limit)
	}
	return b, nil
}

// install downloads and checks the SDK of version into dir.
func install(version, dir string) error {
	base := "https://github.com/beetlebugorg/ztk/releases/download/v" + version
	if u := os.Getenv("ZTK_RUNTIME_URL"); u != "" {
		base = strings.TrimRight(u, "/")
	}
	name := "ztk-runtimes-" + version + ".json"
	fmt.Printf("Downloading the SDK of ztk %s from %s.\n", version, base)
	data, err := get(base+"/"+name, 1<<20)
	if err != nil {
		return fmt.Errorf("no release of ztk %s: %v", version, err)
	}
	sigHex, err := get(base+"/"+name+".sig", 1024)
	if err != nil {
		return err
	}
	sig, err := hex.DecodeString(strings.TrimSpace(string(sigHex)))
	key, _ := hex.DecodeString(publicKey)
	if err != nil || len(sig) != ed25519.SignatureSize || !ed25519.Verify(ed25519.PublicKey(key), data, sig) {
		return fmt.Errorf("the signature of %s does not check", name)
	}
	var m manifest
	if err := json.Unmarshal(data, &m); err != nil {
		return fmt.Errorf("%s: %v", name, err)
	}
	if m.Version != version {
		return fmt.Errorf("%s is the manifest of ztk %s", name, m.Version)
	}
	t, err := target()
	if err != nil {
		return err
	}
	var e *entry
	for i := range m.Runtimes {
		if m.Runtimes[i].Target == "sdk-"+t {
			e = &m.Runtimes[i]
		}
	}
	if e == nil {
		return fmt.Errorf("the release of ztk %s has no SDK for %s", version, t)
	}
	if e.Size > maxSize {
		return fmt.Errorf("the SDK of %s is too large", t)
	}
	gz, err := get(base+"/"+e.Asset, maxSize)
	if err != nil {
		return err
	}
	zr, err := gzip.NewReader(bytes.NewReader(gz))
	if err != nil {
		return fmt.Errorf("%s: %v", e.Asset, err)
	}
	zipData, err := io.ReadAll(io.LimitReader(zr, e.Size+1))
	if err != nil {
		return fmt.Errorf("%s: %v", e.Asset, err)
	}
	sum := sha256.Sum256(zipData)
	if int64(len(zipData)) != e.Size || hex.EncodeToString(sum[:]) != e.Sha256 {
		return fmt.Errorf("the SHA-256 of %s does not check", e.Asset)
	}
	return unpack(zipData, dir)
}

// unpack writes the zip into dir through dir.part, so a stopped install
// leaves no folder.
func unpack(data []byte, dir string) error {
	zr, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		return err
	}
	part := dir + ".part"
	os.RemoveAll(part)
	if err := os.MkdirAll(part, 0o755); err != nil {
		return err
	}
	for _, f := range zr.File {
		name := filepath.FromSlash(f.Name)
		if !filepath.IsLocal(name) {
			os.RemoveAll(part)
			return fmt.Errorf("the SDK has a bad path: %s", f.Name)
		}
		p := filepath.Join(part, name)
		if f.FileInfo().IsDir() {
			if err := os.MkdirAll(p, 0o755); err != nil {
				return err
			}
			continue
		}
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			return err
		}
		r, err := f.Open()
		if err != nil {
			return err
		}
		mode := os.FileMode(0o644)
		if f.Mode()&0o111 != 0 || strings.Contains(f.Name, ".so") || strings.HasSuffix(f.Name, ".dylib") || strings.HasSuffix(f.Name, ".dll") {
			mode = 0o755
		}
		w, err := os.OpenFile(p, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, mode)
		if err == nil {
			_, err = io.Copy(w, r)
			if cerr := w.Close(); err == nil {
				err = cerr
			}
		}
		r.Close()
		if err != nil {
			os.RemoveAll(part)
			return err
		}
	}
	if !exists(filepath.Join(part, "ztk.pc")) {
		os.RemoveAll(part)
		return errors.New("the SDK has no ztk.pc")
	}
	os.RemoveAll(dir)
	return os.Rename(part, dir)
}

// usePkgConfig copies this program into the SDK and makes it the
// pkg-config of go: `go env -w PKG_CONFIG`.
func usePkgConfig(dir string) error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	name := "ztk-sdk"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	dest := filepath.Join(dir, "bin", name)
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		return err
	}
	b, err := os.ReadFile(exe)
	if err != nil {
		return err
	}
	tmp := dest + ".part"
	if err := os.WriteFile(tmp, b, 0o755); err != nil {
		return err
	}
	if err := os.Rename(tmp, dest); err != nil {
		return err
	}
	out, err := exec.Command("go", "env", "-w", "PKG_CONFIG="+dest).CombinedOutput()
	if err != nil {
		return fmt.Errorf("go env -w PKG_CONFIG: %v: %s", err, strings.TrimSpace(string(out)))
	}
	fmt.Printf("go env PKG_CONFIG is now %s: go build finds the SDK. `go env -u PKG_CONFIG` removes it.\n", dest)
	if runtime.GOOS == "windows" {
		fmt.Printf("Put %s on PATH to run the program: it has the DLLs of ztk.\n", filepath.Join(dir, "bin"))
	}
	return nil
}

func printEnv(dir, shell string) error {
	lib := filepath.Join(dir, "lib")
	vars := [][2]string{{"ZTK_SDK", dir}, {"ZTK_LIB_DIR", lib}, {"PKG_CONFIG_PATH", dir}}
	if runtime.GOOS == "windows" {
		// The DLLs are in bin/; lib/ has their import libraries.
		vars = append(vars, [2]string{"PATH", filepath.Join(dir, "bin") + string(os.PathListSeparator) + os.Getenv("PATH")})
	} else {
		vars = append(vars, [2]string{"RUSTFLAGS", "-C link-arg=-Wl,-rpath," + lib})
	}
	for _, v := range vars {
		switch shell {
		case "sh":
			fmt.Printf("export %s='%s'\n", v[0], strings.ReplaceAll(v[1], "'", `'\''`))
		case "pwsh":
			fmt.Printf("$env:%s = '%s'\n", v[0], strings.ReplaceAll(v[1], "'", "''"))
		default:
			return fmt.Errorf("no shell %q: sh or pwsh", shell)
		}
	}
	return nil
}

// pkgConfig answers cgo for the package ztk from the ztk.pc of the SDK
// that has this program in its bin/, and runs the pkg-config of PATH for
// any other package.
func pkgConfig(args []string) int {
	var flags, pkgs []string
	rest := false
	for _, a := range args {
		if rest || !strings.HasPrefix(a, "--") {
			pkgs = append(pkgs, a)
		} else if a == "--" {
			rest = true
		} else {
			flags = append(flags, a)
		}
	}
	if len(pkgs) != 1 || pkgs[0] != "ztk" {
		cmd := exec.Command("pkg-config", args...)
		cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
		if err := cmd.Run(); err != nil {
			var x *exec.ExitError
			if errors.As(err, &x) {
				return x.ExitCode()
			}
			fmt.Fprintf(os.Stderr, "ztk-sdk: pkg-config: %v\n", err)
			return 1
		}
		return 0
	}
	exe, err := os.Executable()
	if err == nil {
		exe, err = filepath.EvalSymlinks(exe)
	}
	pc := ""
	if err == nil {
		pc = filepath.Join(filepath.Dir(filepath.Dir(exe)), "ztk.pc")
	}
	fields, err := readPC(pc)
	if err != nil {
		fmt.Fprintf(os.Stderr, "ztk-sdk: no SDK of ztk at %s: run `%s install`\n", filepath.Dir(pc), self)
		return 1
	}
	var out []string
	for _, f := range flags {
		switch f {
		case "--cflags":
			out = append(out, fields["Cflags"])
		case "--libs":
			out = append(out, fields["Libs"])
		case "--modversion":
			out = append(out, fields["Version"])
		case "--exists":
		default:
			fmt.Fprintf(os.Stderr, "ztk-sdk: pkg-config: no flag %s\n", f)
			return 1
		}
	}
	if len(out) > 0 {
		fmt.Println(strings.Join(out, " "))
	}
	return 0
}

// readPC reads the fields of a file of pkg-config, with its variables
// and ${pcfiledir}. A space in a value of a path gets a backslash, as
// pkg-config writes it.
func readPC(path string) (map[string]string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	vars := map[string]string{"pcfiledir": strings.ReplaceAll(filepath.ToSlash(filepath.Dir(path)), " ", `\ `)}
	expand := func(s string) string {
		for {
			i := strings.Index(s, "${")
			if i < 0 {
				return s
			}
			j := strings.Index(s[i:], "}")
			if j < 0 {
				return s
			}
			s = s[:i] + vars[s[i+2:i+j]] + s[i+j+1:]
		}
	}
	fields := map[string]string{}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || line[0] == '#' {
			continue
		}
		if i := strings.IndexAny(line, "=:"); i > 0 {
			k, v := strings.TrimSpace(line[:i]), expand(strings.TrimSpace(line[i+1:]))
			if line[i] == '=' {
				vars[k] = v
			} else {
				fields[k] = v
			}
		}
	}
	return fields, nil
}
