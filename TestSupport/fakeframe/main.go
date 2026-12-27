// SPDX-License-Identifier: GPL-3.0-only

// Command fakeframe runs stand-ins for Frameo's pairing server and for several
// photo frames, so the app can be tested end to end without real ones. The
// protocol side is unframeo's own test code, not this app's.
package main

import (
	"encoding/hex"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"sync"
	"time"

	"github.com/borje/unframeo/internal/frameo/frameotest"
	"github.com/borje/unframeo/internal/sdg/sdgtest"
)

type frame struct {
	name, code string
	// hidden frames can be paired with but are absent from the local network,
	// like a frame that has since been switched off.
	hidden bool
	// dropAfter is how many photos the first connection takes before the frame
	// hangs up in the middle of the next one.
	dropAfter int
}

var frames = []frame{
	{name: "salon", code: "4829153607"},
	{name: "kuchnia", code: "7316402958"},
	{name: "wylaczona", code: "2222233333", hidden: true},
	{name: "zrywa", code: "5555566666", dropAfter: 2},
}

var errDropped = errors.New("connection dropped on purpose")

// wifiPipe takes photos in at about the speed of a frame on Wi-Fi. With after
// set, it fails once the frame has stored that many photos and is part way
// through another.
type wifiPipe struct {
	*sdgtest.Tunnel
	fake  *frameotest.Frame
	after int
	extra int
}

func (p *wifiPipe) Recv() ([]byte, error) {
	time.Sleep(5 * time.Millisecond)
	if p.after > 0 && len(p.fake.Photos()) >= p.after {
		if p.extra++; p.extra > 3 {
			return nil, errDropped
		}
	}
	return p.Tunnel.Recv()
}

func main() {
	out := flag.String("out", "received", "directory for received photos")
	portFile := flag.String("port-file", "", "file to write the server's port to")
	flag.Parse()

	grid, err := sdgtest.NewGrid()
	if err != nil {
		log.Fatal(err)
	}
	for _, f := range frames {
		if err := start(grid, f, *out); err != nil {
			log.Fatal(err)
		}
	}
	if err := os.WriteFile(*portFile, fmt.Append(nil, grid.Port()), 0o644); err != nil {
		log.Fatal(err)
	}
	log.Printf("pairing server on port %d", grid.Port())
	select {}
}

func start(grid *sdgtest.Grid, f frame, out string) error {
	long, err := sdgtest.NewKeyPair()
	if err != nil {
		return err
	}

	var mu sync.Mutex
	paired := map[sdgtest.Key]bool{}
	grid.AddPairingAs(long, f.code[:len(f.code)-3], func(t *sdgtest.Tunnel) {
		sdgtest.PairingDevice(f.code, func(err error) { log.Printf("%s: pairing: %v", f.name, err) })(t)
		mu.Lock()
		defer mu.Unlock()
		paired[t.Client()] = true
		log.Printf("%s: paired with %x", f.name, t.Client())
	})
	if f.hidden {
		return nil
	}

	ln, err := net.Listen("tcp", ":0")
	if err != nil {
		return err
	}
	instance := hex.EncodeToString(long.Public[:])[:63]
	port := fmt.Sprint(ln.Addr().(*net.TCPAddr).Port)
	if err := exec.Command("dns-sd", "-R", instance, "_frameo._tcp", "local", port).Start(); err != nil {
		return err
	}
	log.Printf("%s: listening on port %s, code %s", f.name, port, f.code)

	known := func(k sdgtest.Key) bool {
		mu.Lock()
		defer mu.Unlock()
		return paired[k]
	}
	connections, saved := 0, 0
	go sdgtest.ServeLocal(ln, long, known, func(t *sdgtest.Tunnel) {
		mu.Lock()
		connections++
		first := connections == 1
		mu.Unlock()

		fake := frameotest.New()
		fake.AsksWhoIsCalling = true
		pipe := &wifiPipe{Tunnel: t, fake: fake}
		if first {
			pipe.after = f.dropAfter
		}
		err := fake.Serve(pipe)

		mu.Lock()
		defer mu.Unlock()
		log.Printf("%s: connection from %q ended after %d photos: %v", f.name, fake.ClientNames(), len(fake.Photos()), err)
		for _, p := range fake.Photos() {
			saved++
			path := filepath.Join(out, f.name, fmt.Sprintf("%02d.%s", saved, p.Media.GetFileExtension()))
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				log.Print(err)
			}
			if err := os.WriteFile(path, p.Data, 0o644); err != nil {
				log.Print(err)
			}
			log.Printf("%s: saved %s, %d bytes, %v", f.name, path, len(p.Data), p.Media)
		}
	})
	return nil
}
