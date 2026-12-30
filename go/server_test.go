package server

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/bencode"
	"github.com/anacrolix/torrent/metainfo"
)

type fakeTorrentReader struct {
	pos           int64
	responsive    bool
	readaheadFunc torrent.ReadaheadFunc
	ctx           context.Context
}

func (f *fakeTorrentReader) Read(p []byte) (int, error) {
	for index := range p {
		p[index] = 'a'
	}
	f.pos += int64(len(p))
	return len(p), nil
}

func (f *fakeTorrentReader) Seek(offset int64, whence int) (int64, error) {
	f.pos = resolveSeekPosition(f.pos, 1<<30, offset, whence)
	return f.pos, nil
}

func (f *fakeTorrentReader) Close() error {
	return nil
}

func (f *fakeTorrentReader) ReadContext(_ context.Context, p []byte) (int, error) {
	return f.Read(p)
}

func (f *fakeTorrentReader) SetContext(ctx context.Context) {
	f.ctx = ctx
}

func (f *fakeTorrentReader) SetReadahead(_ int64) {}

func (f *fakeTorrentReader) SetReadaheadFunc(fn torrent.ReadaheadFunc) {
	f.readaheadFunc = fn
}

func (f *fakeTorrentReader) SetResponsive() {
	f.responsive = true
}

func TestSanitizeConfigDefaultsToLoopback(t *testing.T) {
	config, err := sanitizeConfig(&Config{Path: t.TempDir()})
	if err != nil {
		t.Fatalf("sanitizeConfig returned error: %v", err)
	}

	if config.Address != "127.0.0.1:0" {
		t.Fatalf("expected loopback default address, got %q", config.Address)
	}
}

func TestSanitizeConfigRejectsNonLoopbackAddress(t *testing.T) {
	_, err := sanitizeConfig(&Config{Path: t.TempDir(), Address: "192.168.1.20:8080"})
	if err == nil {
		t.Fatal("expected sanitizeConfig to reject non-loopback address")
	}
}

func TestResolveTorrentDataPathRejectsTraversal(t *testing.T) {
	_, err := resolveTorrentDataPath(t.TempDir(), "../outside")
	if err == nil {
		t.Fatal("expected traversal path to be rejected")
	}
}

func TestParseRequestBodyRejectsMultipleJSONValues(t *testing.T) {
	recorder := httptest.NewRecorder()
	request := httptest.NewRequest("POST", "/torrent/addmagnet", strings.NewReader(`{"magnet":"a"}{"magnet":"b"}`))

	var payload addMagnetBody
	err := parseRequestBody(recorder, request, &payload)
	if err == nil {
		t.Fatal("expected parseRequestBody to reject multiple JSON values")
	}
	if recorder.Code != 400 {
		t.Fatalf("expected HTTP 400, got %d", recorder.Code)
	}
}

func TestParseRequestBodyRejectsOversizedPayload(t *testing.T) {
	largeBody := bytes.NewBufferString(`{"magnet":"`)
	largeBody.Write(bytes.Repeat([]byte("a"), int(maxJSONBodyBytes)))
	largeBody.WriteString(`"}`)

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest("POST", "/torrent/addmagnet", largeBody)

	var payload addMagnetBody
	err := parseRequestBody(recorder, request, &payload)
	if err == nil {
		t.Fatal("expected oversized payload to be rejected")
	}
	if recorder.Code != 400 {
		t.Fatalf("expected HTTP 400, got %d", recorder.Code)
	}
}

func TestWithDefaultTrackersAddsTrackersOnlyWhenMissing(t *testing.T) {
	bare := "magnet:?xt=urn:btih:33ea86f8489f38cacff82a44c298fa17c844c82b"
	got := withDefaultTrackers(bare)
	if !strings.Contains(got, "tr=") {
		t.Fatalf("expected default trackers on a magnet with none, got %q", got)
	}
	if !strings.Contains(got, "nyaa.tracker.wf") {
		t.Fatalf("expected the Nyaa tracker to be added, got %q", got)
	}

	withTracker := bare + "&tr=" + "udp%3A%2F%2Ftracker.example%3A80"
	if got := withDefaultTrackers(withTracker); got != withTracker {
		t.Fatalf("expected an existing tracker list to be left unchanged, got %q", got)
	}
}

func TestIsAllowedOriginOnlyAcceptsLocalOrigins(t *testing.T) {
	if !isAllowedOrigin("http://localhost:3000") {
		t.Fatal("expected localhost origin to be allowed")
	}
	if !isAllowedOrigin("http://127.0.0.1:8080") {
		t.Fatal("expected loopback origin to be allowed")
	}
	if isAllowedOrigin("https://example.com") {
		t.Fatal("expected remote origin to be rejected")
	}
}

func TestNewTorrentHTTPTransportIsTunedForFallbacks(t *testing.T) {
	transport := newTorrentHTTPTransport()
	if transport == nil {
		t.Fatal("expected a transport instance")
	}
	if !transport.ForceAttemptHTTP2 {
		t.Fatal("expected HTTP/2 to be enabled")
	}
	if transport.MaxIdleConnsPerHost < 16 {
		t.Fatalf("expected connection pooling per host, got %d", transport.MaxIdleConnsPerHost)
	}
	if transport.ResponseHeaderTimeout != httpResponseHeaderTimeout {
		t.Fatalf("expected response header timeout %s, got %s", httpResponseHeaderTimeout, transport.ResponseHeaderTimeout)
	}
}

func TestCollectTorrentFallbacksIncludesLegacyMagnetParams(t *testing.T) {
	values, err := url.ParseQuery(
		"magnet=magnet%3A%3Fxt%3Durn%3Abtih%3Aabc123%26dn%3DExample&xs=https%3A%2F%2Fmeta.example%2Fmovie.torrent&as=https%3A%2F%2Fbackup.example%2Fmovie.torrent&ws=https%3A%2F%2Fcdn.example%2Fmovie.mkv&source=https%3A%2F%2Fexplicit.example%2Fmovie.torrent&webseed=https%3A%2F%2Fexplicit-cdn.example%2Fmovie.mkv",
	)
	if err != nil {
		t.Fatalf("ParseQuery failed: %v", err)
	}

	sources, webseeds := collectTorrentFallbacks(values)

	if len(sources) != 3 {
		t.Fatalf("expected 3 sources, got %d: %#v", len(sources), sources)
	}
	if len(webseeds) != 2 {
		t.Fatalf("expected 2 webseeds, got %d: %#v", len(webseeds), webseeds)
	}
	if values.Get("magnet") != "magnet:?xt=urn:btih:abc123&dn=Example" {
		t.Fatalf("expected magnet payload to stay intact, got %q", values.Get("magnet"))
	}
}

func TestConfigureStreamReaderBoostsReadaheadAfterLargeSeek(t *testing.T) {
	fakeReader := &fakeTorrentReader{}
	streamReader := configureStreamReader(fakeReader, 1<<30, true)

	if !fakeReader.responsive {
		t.Fatal("expected stream reader to enable responsive mode")
	}
	if fakeReader.readaheadFunc == nil {
		t.Fatal("expected stream reader to install a readahead function")
	}

	ctx := context.Background()
	fakeReader.SetContext(ctx)
	if fakeReader.ctx != ctx {
		t.Fatal("expected reader context to be stored")
	}

	baseReadahead := fakeReader.readaheadFunc(torrent.ReadaheadContext{})
	if _, err := streamReader.Seek(32<<20, io.SeekStart); err != nil {
		t.Fatalf("seek failed: %v", err)
	}

	boostedReadahead := fakeReader.readaheadFunc(torrent.ReadaheadContext{
		ContiguousReadStartPos: 32 << 20,
		CurrentPos:             32 << 20,
	})

	if boostedReadahead <= baseReadahead {
		t.Fatalf("expected boosted readahead to be greater than base, got base=%d boosted=%d", baseReadahead, boostedReadahead)
	}
}

// Una risposta senza metadati non può saltare la prossima attesa dei peer.
func TestCacheAttendeElencoFile(t *testing.T) {
	id := strings.Repeat("1", 40)
	t.Cleanup(func() { torrentCache.Delete(id) })
	torrentCache.Store(id, &TorrentMetadata{InfoHash: id, UpdatedAt: time.Now()})
	if _, disponibile := getCachedTorrentMetadata(id); disponibile {
		t.Fatal("Il motore ha considerato pronto un torrent senza metadati")
	}
	torrentCache.Store(id, &TorrentMetadata{
		InfoHash:  id,
		Files:     []FileMetadata{{Path: "esempio.mp4", Size: 8192}},
		UpdatedAt: time.Now(),
	})
	meta, disponibile := getCachedTorrentMetadata(id)
	if !disponibile || len(meta.Files) != 1 {
		t.Fatal("I metadati completi non sono stati riutilizzati")
	}
	meta.UpdatedAt = time.Now().Add(-6 * time.Minute)
	if _, disponibile := getCachedTorrentMetadata(id); disponibile {
		t.Fatal("I metadati scaduti non sono stati eliminati")
	}
	if cacheTorrentMetadata(nil) != nil {
		t.Fatal("Un torrent assente non deve produrre metadati")
	}
}

// Due client reali isolati su loopback: niente tracker, rete esterna o dati di terzi.
func clientDiProva(t *testing.T, directory string, seme bool) *torrent.Client {
	t.Helper()
	config := torrent.NewDefaultClientConfig()
	config.DataDir = directory
	config.ListenHost = func(string) string { return "127.0.0.1" }
	config.ListenPort = 0
	config.DisableIPv6 = true
	config.DisableUTP = true
	config.NoDHT = true
	config.NoDefaultPortForwarding = true
	config.DisableTrackers = true
	config.DisablePEX = true
	config.Seed = seme
	c, err := torrent.NewClient(config)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	return c
}

func TestRiproduzioneLocaleConPeerRitardato(t *testing.T) {
	origine := t.TempDir()
	nome := "Esempio 漢字 + prova [1] #2.mp4"
	dati := bytes.Repeat([]byte("campione locale 0123456789abcdef"), 8192)
	path := filepath.Join(origine, nome)
	if err := os.WriteFile(path, dati, 0600); err != nil {
		t.Fatal(err)
	}
	info := metainfo.Info{PieceLength: 16384}
	if err := info.BuildFromFilePath(path); err != nil {
		t.Fatal(err)
	}
	meta := metainfo.MetaInfo{}
	meta.SetDefaults()
	encoded, err := bencode.Marshal(info)
	if err != nil {
		t.Fatal(err)
	}
	meta.InfoBytes = encoded
	seme := clientDiProva(t, origine, true)
	fileOrigine, err := seme.AddTorrent(&meta)
	if err != nil {
		t.Fatal(err)
	}
	fileOrigine.VerifyData()
	lettore := clientDiProva(t, t.TempDir(), false)
	file, err := lettore.AddTorrent(&meta)
	if err != nil {
		t.Fatal(err)
	}
	hash := file.InfoHash().String()
	prima, porta := torrentCli, listenPort
	torrentCli, listenPort = lettore, 0
	defer func() {
		torrentCli, listenPort = prima, porta
		torrentCache.Delete(hash)
	}()
	web := httptest.NewServer(setupRoutes())
	defer web.Close()
	client := web.Client()
	client.Timeout = 16 * time.Second
	resp, err := client.Get(web.URL + "/torrent/play?infohash=" + hash)
	if err != nil {
		t.Fatal(err)
	}
	playlist, err := io.ReadAll(resp.Body)
	resp.Body.Close()
	righe := strings.Split(strings.TrimSpace(string(playlist)), "\n")
	if err != nil || resp.StatusCode != 200 || len(righe) != 3 {
		t.Fatalf("Elenco locale non valido: HTTP %d", resp.StatusCode)
	}
	if !strings.HasPrefix(righe[2], web.URL+"/torrent/stream?") {
		t.Fatal("Indirizzo del lettore inatteso")
	}
	// Il lettore deve poter conoscere lunghezza e intervallo prima dell'arrivo
	// del primo pezzo, senza interrompere e riaprire il trasferimento.
	richiedi := func(intervallo string) *http.Response {
		t.Helper()
		richiesta, err := http.NewRequest(http.MethodGet, righe[2], nil)
		if err != nil {
			t.Fatal(err)
		}
		richiesta.Header.Set("Range", intervallo)
		risposta, err := client.Do(richiesta)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { risposta.Body.Close() })
		return risposta
	}
	pronto := make(chan struct{})
	connesso := make(chan int, 1)
	go func() {
		select {
		case <-pronto:
		case <-time.After(2 * time.Second):
		}
		connesso <- file.AddClientPeer(seme)
	}()
	risposta := richiedi("bytes=0-4095")
	if file.BytesCompleted() > 0 {
		t.Error("Il server ha trattenuto le intestazioni fino all'arrivo dei dati")
	}
	close(pronto)
	if <-connesso == 0 {
		t.Fatal("Collegamento locale non avviato")
	}
	confronta := func(res *http.Response, attesi []byte) {
		t.Helper()
		payload, err := io.ReadAll(res.Body)
		if res.StatusCode != 206 || res.Header.Get("Content-Type") != "video/mp4" ||
			err != nil || !bytes.Equal(payload, attesi) {
			t.Fatalf("Intervallo errato: HTTP %d, %d byte, %v", res.StatusCode, len(payload), err)
		}
	}
	confronta(risposta, dati[:4096])
	confronta(richiedi("bytes=-512"), dati[len(dati)-512:])
	confronta(richiedi("bytes=20001-30000"), dati[20001:30001])
	confronta(richiedi("bytes=0-"), dati)
	stats := parseTorrentStats(file)
	if stats.BytesReadUsefulData == 0 || stats.ConnectedSeeders > stats.ActivePeers {
		t.Error("I contatori non corrispondono ai byte ricevuti o ai peer connessi")
	}
	if file.Files()[0].Priority() != torrent.PiecePriorityHigh {
		t.Error("Persa la priorità scelta per il video in riproduzione")
	}
}
