// Solo ramo di prova iPhone 145. Nessun nuovo repository nel telefono,
// nessuna scrittura in Isar. Non sostituire codice locale o personalizzato.
// Estensioni: adam72881/mangayomi-anime-extensions @ 1d05e69282d097c4b1f1ff4e318cec5587cba358
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/app_build.dart';
import 'package:mangayomi/models/source.dart';

typedef IPhonePreview = ({String code, String version});

IPhonePreview? iphone145Preview(Source source) {
  if (appBuildNumber != 145 ||
      source.isLocal == true ||
      source.sourceCodeLanguage != SourceCodeLanguage.javascript) {
    return null;
  }
  final entry = _previews[source.id];
  final installed = source.sourceCode;
  if (entry == null ||
      source.sourceCodeUrl != entry.url ||
      installed == null ||
      installed.isEmpty) {
    return null;
  }
  final digest = sha256.convert(utf8.encode(installed)).toString();
  if (!entry.official.contains(digest)) return null;
  return entry.preview;
}

const _previews = <int, ({String url, Set<String> official, IPhonePreview preview})>{
  9284011653: (
    url: 'https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/src/livecamrips.js',
    official: {
      'ff79945c9cba6d62a9a931667c9f1ad9d130f0b2377b482e069b1543ed8d4bc1',
      '710108c325e287972ddcaee02dd5b983b5203f7ef7d889d6adce18522a47313f',
      '6eeac886ffe0f27df8ea7af0d2cb4932b1568ac04f882f25b376f84e84550bc9',
    },
    preview: (
      version: '1.4.5',
      code: r'''const mangayomiSources = [
    {
        "name": "LiveCamRips",
        "lang": "en",
        "baseUrl": "https://livecamrips.to",
        "apiUrl": "",
        "iconUrl": "https://livecamrips.to/ico/apple-touch-icon.png",
        "typeSource": "single",
        "isNsfw": true,
        "itemType": 1,
        "version": "1.4.5",
        "dateFormat": "",
        "dateFormatLocale": "",
        "pkgPath": "anime/src/it/livecamrips.js",
    },
];

const BASE = "https://livecamrips.to";
const IMAGES = "https://images.livecamrips.to";
const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
const ORDER_KEY = "livecamrips_profile_order";
const COVER_KEY = "livecamrips_profile_covers";
const PROGRESS_KEY = "livecamrips_profile_pages";
const SHOWN_KEY = "livecamrips_shown_profiles";
const PAUSE_KEY = "livecamrips_retry_at";
const LOAD_KEY = "livecamrips_profile_load";
// Il sito accetta una dozzina di pagine ogni 10 secondi, poi risponde 429 e si
// riapre dopo pochi secondi. Con una pagina ogni 0,85 s non ha mai rifiutato.
const BURST = 11;
const PACE = 850;
const ORDERS = ["newest", "oldest", "views", "likes"];
const SECTIONS = [
    ["/category/Featured", "Video in evidenza"],
    ["/category/All", "Tutti i video"],
    ["/models", "Profili"],
    ["/category/Couple", "Coppie"],
    ["/category/Female", "Donne"],
    ["/category/Trans", "Trans"],
    ["/website/BongaCams", "BongaCams"],
    ["/website/Cam4", "Cam4"],
    ["/website/Camsoda", "Camsoda"],
    ["/website/Chaturbate", "Chaturbate"],
    ["/website/Stripchat", "Stripchat"],
];

class DefaultExtension extends MProvider {
    hasApi(name, minBuild) {
        if (typeof mangayomi === "undefined" || !mangayomi ||
            typeof mangayomi.has !== "function" || !mangayomi.has(name)) return false;
        // Le build precedenti espongono gli stessi flag ma non tutte le correzioni.
        return !minBuild || (/^\d+$/.test(String(mangayomi.build)) && Number(mangayomi.build) >= minBuild);
    }

    constructor() {
        super();
        this.client = new Client();
        this._pending = {};
        this._profiles = {};
        this._queue = Promise.resolve();
        this._pause = 0;
    }

    getHeaders(referer) {
        return {
            "User-Agent": UA,
            "Referer": referer || (BASE + "/"),
        };
    }

    onTv() {
        return typeof Mly !== "undefined" && !!(Mly && Mly.runtime);
    }

    readStore(key) {
        try {
            return String(new SharedPreferences().getString(key, "") || "");
        } catch (e) {
            return "";
        }
    }

    writeStore(key, value) {
        try {
            new SharedPreferences().setString(key, value);
        } catch (e) {}
    }

    order() {
        var choice;
        try {
            choice = new SharedPreferences().get(ORDER_KEY);
        } catch (e) {}
        if (ORDERS.indexOf(choice) >= 0) return choice;
        return ORDERS[Number(choice)] || "newest";
    }

    fastLoad() {
        var choice;
        try {
            choice = new SharedPreferences().get(LOAD_KEY);
        } catch (e) {}
        return choice === "fast" || Number(choice) === 1;
    }

    local(url) {
        var path = String(url || "").trim().replace(/^https:\/\/livecamrips\.to(?=\/)/i, "");
        if (!/^\/(?!\/)/.test(path) || /[\\\s#]|\/\.\.?(?:\/|$)/.test(path)) return "";
        return path;
    }

    text(node) {
        return String(node && node.text || "").replace(/\s+/g, " ").trim();
    }

    // Una pagina normale può citare la verifica negli script o nel titolo
    // di un contenuto. Esamina solo la risposta corrente e il titolo della pagina.
    browserCheck(response, status, reason) {
        if (status && status !== 200 && status !== 403 && status !== 503) return false;
        var raw = typeof response === "string" ? response : response && response.body;
        if (raw && (typeof raw === "object" || /^\s*[\[{]/.test(raw))) return false;
        var h = response && response.headers || {};
        for (var k of Object.keys(h)) {
            if (k.toLowerCase() === "cf-mitigated") return /(?:^|,)\s*challenge\s*(?:,|$)/i.test(String(h[k]));
        }
        // Dalla 145 il client conserva il segnale del server nella risposta.
        // Un titolo o un messaggio di errore non devono aprire il browser.
        if (this.hasApi("http", 145)) return false;
        if (/cloudflare (?:verification required|browser check)|verifica cloudflare richiesta/i.test(reason || "")) return true;
        if (typeof raw !== "string" || !/^\s*</.test(raw)) return false;
        // Compatibilità con i client precedenti che potevano omettere
        // l'intestazione o restituire un errore invece della risposta.
        var start = raw.slice(0, 32768);
        var head = start.split(/<body\b|<\/head\s*>/i)[0];
        var title = /<title\b[^>]*>\s*(?:Just a moment|Un attimo|Checking your browser)[.…\s]*<\/title\s*>/i;
        return title.test(head) && (status === 403 || status === 503 ||
            /_cf_chl_opt|cf-browser-verification|challenge-platform\//.test(start));
    }

    // Apri solo la pagina pubblica che ha risposto, mai URL presi dall'errore,
    // ricerche, profili, identificativi video o parametri della richiesta.
    verificationPage(url) {
        var home = BASE + "/";
        if (typeof url !== "string" || url.indexOf(home) !== 0) return home;
        var path = url.slice(BASE.length).split(/[?#]/)[0];
        if (/^\/models\/(?:featured\/[1-9]\d{0,6}|[A-Z0](?:\/[1-9]\d{0,6})?)$/.test(path)) return BASE + path;
        var section = path.replace(/\/[1-9]\d{0,6}$/, "");
        if (SECTIONS.some(function (pair) { return pair[0] === section; })) return BASE + path;
        return home;
    }

    // Il client può rifiutare la richiesta con una stringa, un Error o una
    // risposta annidata. Interpreta la causa, non mostrare URL o intestazioni.
    requestError(name, err, url) {
        var res = err && err.response || err || {};
        var status = Number(res.statusCode || res.status || (err && (err.statusCode || err.status)));
        var cause = err && err.cause || {};
        var reason = [typeof err === "string" ? err : err && err.message,
            err && err.name, err && err.code, cause.code, cause.message,
            typeof res === "string" ? res : res.message, res.code, res.reasonPhrase]
            .filter(function (v) { return typeof v === "string" || typeof v === "number"; }).join(" ");
        if (!(status >= 300 && status < 600)) {
            var http = /(?:^|\bHTTP(?:\/[\d.]+)?(?:\s+error)?|\bstatus(?:[ _-]*code)?)\s*[:=]?\s*([45]\d\d)\b/i.exec(reason);
            status = http ? Number(http[1]) : 0;
        }
        // Un 403 da solo o la semplice intestazione Server non bastano.
        if (this.browserCheck(res, status, reason)) {
            // Il 403 da solo non giustifica l’apertura di una pagina. La TV
            // e gli host video esterni non offrono il controllo della fonte.
            var interactive = name === "LiveCamRips" && this.hasApi("webview", 138) && !this.onTv() &&
                !/^(?:tizen|webos)$/i.test(mangayomi.os || "");
            var marker = interactive ? "NEEDS_USER_VERIFICATION " + this.verificationPage(url) + " " : "";
            var verification = new Error(marker + name + ": il sito richiede una verifica nel browser.");
            verification.status = status;
            return verification;
        }
        if (status) return this.errorFor(name, status, res);

        // Codici di NSURLErrorDomain e messaggi del client Dart/QuickJS.
        var message;
        if (/cancel(?:led|ed)|aborterror|\bECANCELED\b|-999\b/i.test(reason)) {
            message = "richiesta annullata.";
        } else if (/failed host lookup|cannot find host|could not resolve|name or service not known|nodename nor servname|ENOTFOUND|EAI_AGAIN|-100[36]\b/i.test(reason)) {
            message = "impossibile trovare l’indirizzo del sito (DNS). Controlla se il sito si apre nel browser.";
        } else if (/certificate|handshake|\b(?:TLS|SSL)\b|secure connection|-120[0-6]\b/i.test(reason)) {
            message = "connessione sicura non riuscita (TLS). Controlla data e ora del dispositivo.";
        } else if (/timed?\s*out|ETIMEDOUT|-1001\b/i.test(reason)) {
            message = "tempo di attesa scaduto. Riprova tra poco.";
        } else if (/offline|not connected to the internet|network is unreachable|ENETUNREACH|-1009\b/i.test(reason)) {
            message = "rete non disponibile. Controlla la connessione del dispositivo.";
        } else if (/connection (?:reset|closed|refused|aborted|was lost)|ECONN(?:RESET|REFUSED|ABORTED)|broken pipe|-100[45]\b/i.test(reason)) {
            message = "connessione al server interrotta o rifiutata. Riprova tra poco.";
        } else if (/is not a subtype of type|type cast|http bridge|sendMessage is not defined/i.test(reason)) {
            message = "errore del client HTTP di Mangayomi. Controlla se è disponibile un aggiornamento dell’app.";
        } else {
            message = "richiesta non riuscita senza codice HTTP. Controlla il Registro estensione di Mangayomi.";
        }
        var error = new Error(name + ": " + message);
        error.status = 0;
        return error;
    }

    errorFor(name, status, response) {
        var message = name + ": risposta HTTP " + status + ".";
        if (status === 429) {
            var headers = response && response.headers || {};
            var value = String(headers["retry-after"] || headers["Retry-After"] || "");
            var until = /^\d+$/.test(value) ? Date.now() + Number(value) * 1000 : Date.parse(value);
            if (!(until > Date.now())) until = Date.now() + (name === "LiveCamRips" ? 15000 : 60000);
            if (name === "LiveCamRips") {
                this._pause = until;
                this.writeStore(PAUSE_KEY, String(until));
            }
            message = name + ": troppe richieste. Riprova più tardi (HTTP 429).";
        } else if (status === 403) {
            message = name + ": accesso al contenuto negato (HTTP 403).";
        } else if (status === 404 || status === 410) {
            message = name + ": contenuto non disponibile (HTTP " + status + ").";
        }
        var error = new Error(message);
        error.status = status;
        return error;
    }

    async request(url, headers, name, postData) {
        var res;
        try {
            if (postData != null) {
                res = await this.client.post(url, headers, postData);
            } else if (url.indexOf(BASE + "/") === 0) {
                // La pausa dopo il 429 è gestita qui, non dal client nativo.
                res = await this.client.get(url, headers, 15000, { retry: false });
            } else {
                res = await this.client.get(url, headers);
            }
        } catch (e) {
            throw this.requestError(name, e, url);
        }
        if (res == null || res.statusCode === 0 || res.status === 0) {
            throw this.requestError(name, res, url);
        }
        var code = Number(res && (res.statusCode || res.status)) || 0;
        // Alcuni client restituiscono il 302 di MixDrop, altri lo seguono già.
        if (code === 302 && /^https:\/\/mdzsmutpcvykb\.net\/e\//i.test(url)) {
            var location = String(res.headers && (res.headers.location || res.headers.Location) || "");
            if (/^https:\/\/mxdrop\.st\/e\//i.test(location)) return this.request(location, headers, name);
            // Il secondo dominio osservato conserva lo stesso codice video.
            // Non trasferire credenziali né seguire altri indirizzi dal 302.
            var path = /^https:\/\/mdzsmutpcvykb\.net(\/e\/[\w-]+)$/i.exec(url);
            if (path && location === "https://mixdroop.net" + path[1]) {
                return this.request(location, { "User-Agent": UA }, name);
            }
        }
        if (code >= 300 || this.browserCheck(res, code, "")) throw this.requestError(name, res, url);
        if (postData != null && res && res.body && typeof res.body === "object") {
            return JSON.stringify(res.body);
        }
        var body = typeof res === "string" ? res : String(res && res.body || "");
        if (!body.trim()) {
            var empty = new Error(name + ": risposta vuota.");
            empty.empty = true;
            throw empty;
        }
        return body;
    }

    pageHeaders() {
        var headers = this.getHeaders();
        headers["Accept"] = "text/html,application/xhtml+xml";
        headers["Accept-Language"] = "en-US,en;q=0.9";
        return headers;
    }

    // Una sola lettura per indirizzo, anche se l'app apre più volte la stessa scheda.
    async page(path) {
        if (!path || path !== this.local(path)) throw new Error("Indirizzo LiveCamRips non valido.");
        if (this._pending[path]) return this._pending[path];
        var self = this;
        var task = this._queue.then(async function () {
            var pause = Math.max(self._pause, Number(self.readStore(PAUSE_KEY)) || 0);
            if (pause > Date.now()) {
                throw new Error("LiveCamRips ha limitato le richieste. Riprova tra " + Math.ceil((pause - Date.now()) / 1000) + " s.");
            }
            var html = await self.request(BASE + path, self.pageHeaders(), "LiveCamRips");
            var doc = new Document(html);
            if (!doc.selectFirst("h1")) throw new Error("LiveCamRips non ha restituito la pagina richiesta.");
            return doc;
        });
        this._pending[path] = task;
        this._queue = task.then(function () {}, function () {});
        try {
            return await task;
        } finally {
            delete this._pending[path];
        }
    }

    // Stessa miniatura PNG costruita da ImageFallback sul sito, senza dipendere
    // dal dominio del lettore o fare richieste aggiuntive per ciascuna copertina.
    thumbnail(id) {
        if (!/^\d+$/.test(String(id || ""))) return "";
        return IMAGES + "/" + Math.floor(Number(id) / 10000) + "/" + id + ".png";
    }

    nextPage(doc) {
        var next = doc.selectFirst("a.tm-btn-next");
        if (!next || /\bdisabled\b/.test(next.attr("class") || "")) return "";
        return this.local(next.attr("href"));
    }

    stamp(date) {
        var parts = /^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d)$/.exec(date);
        if (!parts) return "";
        return String(new Date(+parts[1], +parts[2] - 1, +parts[3], +parts[4], +parts[5]).getTime());
    }

    rows(doc) {
        var rows = [], seen = {};
        for (var box of doc.select("div.jc-caption")) {
            var card = box.selectFirst("figure.tm-video-item a");
            var link = this.local(card && card.attr("href"));
            var video = /^\/video\/(\d+)$/.exec(link);
            if (!video && !/^\/model\/\d+\/[^/?]+$/.test(link)) continue;
            if (seen[link]) continue;
            var model = box.selectFirst('div.tm-text-gray a[href*="/model/"]');
            var name = this.text(model);
            if (!name) continue;
            var img = card.selectFirst("img");
            var id = video ? video[1] : img && img.attr("data-thumb-id");
            var date = (this.text(box).match(/\d{4}-\d{2}-\d{2} \d{2}:\d{2}/) || [])[0] || "";
            var owner = this.modelPath(this.local(model.attr("href")));
            seen[link] = true;
            rows.push({
                id: video ? video[1] : "",
                coverId: video ? "" : String(id || ""),
                link: link,
                profile: owner ? owner[1] : "",
                name: name,
                imageUrl: this.thumbnail(id) || (img && img.attr("src")) || "",
                date: date,
                duration: this.text(box.selectFirst("figcaption span")),
                site: this.text(box.selectFirst('a[href*="/website/"]')),
                category: this.text(box.selectFirst('a[href*="/category/"]')),
            });
        }
        return rows;
    }

    // La foto scelta dal sito per il profilo non è sempre quella del video
    // più recente. Ricorda solo gli ID delle ultime copertine, anche fra due avvii.
    covers(rows) {
        var current = this._covers;
        if (!current) {
            try {
                current = JSON.parse(this.readStore(COVER_KEY) || "[]");
            } catch (e) {}
        }
        if (!Array.isArray(current)) current = [];
        var map = {}, saved = [];
        var add = function (id, photo) {
            if (saved.length >= 128 || !/^\d+$/.test(id) || !/^\d+$/.test(photo) || map[id]) return;
            map[id] = photo;
            saved.push([id, photo]);
        };
        for (var row of rows || []) {
            if (row.coverId) add(row.link.split("/")[2], row.coverId);
        }
        var changed = saved.length > 0;
        for (var item of current) {
            if (Array.isArray(item)) add(item[0], item[1]);
        }
        if (changed) {
            this._covers = saved;
            this.writeStore(COVER_KEY, JSON.stringify(saved));
        }
        return map;
    }

    profileCard(doc, path, id, first) {
        return {
            name: this.text(doc.selectFirst("h1")) || (first && first.name) || "",
            link: BASE + path,
            imageUrl: this.thumbnail(this.covers()[id]) || (first && first.imageUrl) || "",
        };
    }

    modelPath(path) {
        return /^(\/model\/(\d+)\/[^/?]+)(?:\/\d+)?$/.exec(path);
    }

    async listPage(path, page) {
        if (path === "/category/Featured" && page === 1) path = "/";
        if (page > 1) {
            if (path === "/models") path += "/featured";
            path += "/" + page;
        }
        var doc;
        try {
            doc = await this.page(path);
        } catch (e) {
            if (page > 1 && e.empty) return { rows: [], more: false };
            throw e;
        }
        var rows = this.rows(doc);
        if (rows.some(function (r) { return !!r.coverId; })) this.covers(rows);
        if (!rows.length && doc.selectFirst("div.jc-caption")) {
            throw new Error("Non riesco a leggere le schede di LiveCamRips.");
        }
        var next = this.nextPage(doc);
        var number = next.match(/\/(\d+)\/?(?:\?.*)?$/);
        // Con il nome esatto il sito apre direttamente il profilo: le pagine dopo
        // contengono altri suoi video, non altri risultati della ricerca.
        var more = rows.length > 0 && next !== path && !this.modelPath(next) &&
            !!number && Number(number[1]) === page + 1;
        return { rows: rows, more: more };
    }

    // Sezioni e tag elencano singoli video e lo stesso profilo ricompare nelle
    // pagine dopo. Per gli ultimi tre elenchi aperti ricorda il percorso e, pagina
    // per pagina, fin dove ha letto sul sito e gli ID già mostrati.
    shownLists() {
        var lists;
        try {
            lists = JSON.parse(this.readStore(SHOWN_KEY) || "[]");
        } catch (e) {}
        return (Array.isArray(lists) ? lists : []).filter(function (l) {
            return Array.isArray(l) && Array.isArray(l[1]);
        });
    }

    saveShown(path, pages) {
        var others = this.shownLists().filter(function (l) { return l[0] !== path; });
        this.writeStore(SHOWN_KEY, JSON.stringify([[path, pages]].concat(others.slice(0, 2))));
    }

    // Una sola copertina per profilo, anche se la pagina contiene i suoi video.
    async listAt(path, page) {
        page = Math.max(1, parseInt(page, 10) || 1);
        var own = this.shownLists().filter(function (l) { return l[0] === path; })[0];
        var before = own ? own[1].slice(0, page - 1) : [];
        var seen = {}, added = [], list = [], grouped = false, more = true;
        for (var old of before) {
            for (var known of old.slice(1)) seen[known] = true;
        }
        // Una pagina dell'app può averne lette più di una sul sito.
        var number = before.length && before.length === page - 1 ? before[page - 2][0] + 1 : page;
        var covers = this.covers();
        // Se una pagina ha solo profili già mostrati prova la successiva, al
        // massimo due volte, altrimenti lo scorrimento si fermerebbe lì.
        for (var reads = 0; more && !list.length && reads < 3; reads++, number++) {
            if (reads && typeof setTimeout === "function") {
                await new Promise(function (resolve) { setTimeout(resolve, 350); });
            }
            var found = await this.listPage(path, number);
            more = found.more;
            for (var row of found.rows) {
                if (!row.id || !row.profile) {
                    var name = row.id && row.date ? row.name + " · " + row.date : row.name;
                    list.push({ name: name, imageUrl: row.imageUrl, link: BASE + row.link });
                    continue;
                }
                grouped = true;
                var key = row.profile.split("/")[2];
                if (seen[key]) continue;
                seen[key] = true;
                added.push(key);
                list.push({ name: row.name, imageUrl: this.thumbnail(covers[key]) || row.imageUrl, link: BASE + row.profile });
            }
        }
        // I nomi cercati non vengono salvati.
        if (grouped && path.indexOf("/search/") !== 0) {
            while (before.length < page - 1) before.push([before.length + 1]);
            this.saveShown(path, before.concat([[number - 1].concat(added)]));
        }
        return { list: list, hasNextPage: more && list.length > 0 };
    }

    usesFilters(filters) {
        if (!this.hasApi("filtersOnLists", 135)) return false;
        var section = this.selectValue(filters, "Sezione");
        return !!this.selectValue(filters, "Iniziale del profilo") || (!!section && section !== "/models");
    }

    async getPopular(page, filters) {
        if (this.usesFilters(filters)) return this.search("", page, filters);
        return this.listAt("/models", page);
    }

    async getLatestUpdates(page, filters) {
        if (this.usesFilters(filters)) return this.search("", page, filters);
        return this.listAt("/category/All", page);
    }

    selectValue(filters, name) {
        for (var i = 0; i < (filters || []).length; i++) {
            var f = filters[i];
            if (f && f.type_name === "SelectFilter" && f.name === name && f.values) {
                var v = f.values[f.state];
                return v && v.value ? v.value : "";
            }
        }
        return "";
    }

    async search(query, page, filters) {
        var q = String(query == null ? "" : query).trim();
        if (q) {
            var path = this.local(q.split(/[?#]/)[0].replace(/\/$/, ""));
            var model = this.modelPath(path);
            if (model) {
                // Anche incollando un link paginato si apre un solo profilo.
                if (page > 1) return { list: [], hasNextPage: false };
                var doc = await this.page(model[1]);
                var first = this.rows(doc).filter(function (r) { return !!r.id; })[0];
                var card = this.profileCard(doc, model[1], model[2], first);
                return { list: [card], hasNextPage: false };
            }
            if (/^\/video\/\d+$/.test(path)) {
                var detail = await this.getDetail(path);
                return { list: [{ name: detail.name, imageUrl: detail.imageUrl, link: detail.link }], hasNextPage: false };
            }
            if (q.charAt(0) === "#") {
                var tag = q.slice(1).trim().toLowerCase();
                if (!/^[a-z0-9_-]+$/.test(tag)) throw new Error("Scrivi un solo tag di LiveCamRips dopo #.");
                return this.listAt("/tag/" + tag, page);
            }
            // Il modulo del sito rimanda alla pagina pubblica di ricerca dei profili.
            // Con un nome esatto quella pagina reindirizza al profilo stesso.
            if (/[\\/]/.test(q) || /^\.{1,2}$/.test(q)) throw new Error("Scrivi il nome del profilo da cercare.");
            return this.listAt("/search/" + encodeURIComponent(q), page);
        }
        var letter = this.selectValue(filters, "Iniziale del profilo");
        if (/^[A-Z0]$/.test(letter)) return this.listAt("/models/" + letter, page);
        var section = this.selectValue(filters, "Sezione");
        for (var pair of SECTIONS) {
            if (section === pair[0]) return this.listAt(section, page);
        }
        return this.getPopular(page);
    }

    async videoPage(path) {
        var cached = this._lastVideo;
        if (cached && cached.path === path && Date.now() - cached.time < 90000) return cached;
        var doc = await this.page(path);
        var title = this.text(doc.selectFirst("h1"));
        var author = this.text(doc.selectFirst('h1 a[href*="/model/"]'));
        var date = (title.match(/\d{4}-\d{2}-\d{2} \d{2}:\d{2}/) || [])[0] || "";
        var site = (title.match(/\s-\s+([^-]+?)\s+-\s+\d{4}-\d{2}-\d{2}/) || [])[1] || "";
        var iframe = doc.selectFirst('iframe[id="iframe-video"]');
        var src = String(iframe && iframe.attr("src") || "").trim();
        if (!author || !title) throw new Error("Scheda video LiveCamRips non disponibile.");
        var info = {
            path: path, time: Date.now(), frame: src, author: author, date: date,
            name: date ? author + " · " + date : title,
            site: site, caption: this.text(doc.selectFirst("div.video-caption")),
        };
        this._lastVideo = info;
        return info;
    }

    async singleVideo(path, id) {
        var info = await this.videoPage(path);
        var image = this.thumbnail(id);
        var lines = [info.site, info.date].filter(Boolean);
        var description = [lines.join(" · "), info.caption].filter(Boolean);
        var player = this.player(info.frame);
        if (!player) description.push(this.notPlayable(info.frame));
        var chapter = { name: "Video", url: BASE + path, thumbnailUrl: image };
        if (info.date) chapter.dateUpload = this.stamp(info.date);
        if (this.hasApi("stableEpisodeIds")) chapter.id = "lcr:" + id;
        return {
            name: info.name, link: BASE + path, author: info.author, imageUrl: image,
            description: description.join("\n"), genre: info.site ? [info.site] : [],
            status: 1, chapters: player ? [chapter] : [],
        };
    }

    // Mantiene il punto di lettura di più profili senza salvare pagine, URL
    // temporanei o cookie. Legge anche la singola scheda delle versioni precedenti.
    history() {
        if (this._history) return this._history;
        var old;
        try {
            old = JSON.parse(this.readStore(PROGRESS_KEY) || "[]");
        } catch (e) {}
        return Array.isArray(old) ? old : old && old.key ? [old] : [];
    }

    saveProgress(state) {
        var recent = [state];
        for (var old of this.history()) {
            if (old && old.key !== state.key && recent.length < 4) recent.push(old);
        }
        this._history = recent;
        var saved = recent.slice();
        while (saved.length && JSON.stringify(saved).length > 750000) saved.pop();
        this.writeStore(PROGRESS_KEY, JSON.stringify(saved));
    }

    // Le pagine dopo la prima si leggono dal testo. Un profilo può averne più di
    // cento e passare ogni scheda dal DOM dell'app bloccherebbe lo schermo.
    compactRows(html) {
        var rows = [], seen = {};
        for (var part of html.split(/<div\b[^>]*\bjc-caption\b/).slice(1)) {
            var video = /<a\b[^>]*\bhref="(?:https:\/\/livecamrips\.to)?\/video\/(\d+)"/.exec(part);
            if (!video || seen[video[1]]) continue;
            seen[video[1]] = true;
            var row = [video[1]];
            for (var pattern of [
                /(\d{4}-\d{2}-\d{2} \d{2}:\d{2})/,
                /<figcaption\b[^>]*>\s*<span\b[^>]*>([\s\S]*?)<\/span>/,
                /<a\b[^>]*\/website\/[^>]*>([\s\S]*?)<\/a>/,
                /<a\b[^>]*\/category\/[^>]*>([\s\S]*?)<\/a>/,
            ]) {
                var match = pattern.exec(part);
                row.push(match ? match[1].replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim() : "");
            }
            rows.push(row);
        }
        return rows;
    }

    // Riprende un profilo già letto. In ordine di data i video nuovi sono in cima:
    // basta unirli, senza rileggere tutto il profilo a ogni aggiornamento.
    progress(key, first, total, order) {
        var old = this.history().filter(function (v) { return v && v.key === key; })[0];
        if (!old || !Array.isArray(old.rows) || !old.rows.length || !first.length) return null;
        var age = Date.now() - (old.since || old.time || 0);
        // Ogni due settimane riparte da capo, così spariscono i video rimossi.
        if (!(age >= 0 && age < 1209600000)) return null;
        var known = {};
        for (var row of old.rows) known[row[0]] = true;
        if (order !== "newest") {
            // Per visite e apprezzamenti l'ordine cambia: vale solo se è lo stesso.
            if (old.first !== first[0][0] || age > 86400000) return null;
            return { key: key, first: old.first, since: old.since || old.time, total: total, page: Math.min(old.page, total), rows: old.rows.slice() };
        }
        var fresh = first.findIndex(function (r) { return known[r[0]]; });
        if (fresh < 0) return null;
        var rows = first.slice(0, fresh).concat(old.rows);
        var page = old.page >= old.total ? total : Math.max(1, Math.min(total, Math.floor(rows.length / first.length)) - 1);
        return { key: key, first: first[0][0], since: old.since || old.time, total: total, page: page, rows: rows };
    }

    wait(ms) {
        return new Promise(function (resolve) { setTimeout(resolve, Math.max(0, ms)); });
    }

    // Al primo errore non partono altre letture.
    async readTogether(paths) {
        var self = this, results = [], next = 0, failed = false;
        var worker = async function () {
            while (!failed && next < paths.length) {
                var index = next++;
                try {
                    results[index] = { rows: self.compactRows(await self.request(BASE + paths[index], self.pageHeaders(), "LiveCamRips")) };
                } catch (e) {
                    results[index] = { error: e };
                    failed = true;
                }
            }
        };
        await Promise.all([worker(), worker(), worker(), worker()]);
        return results;
    }

    // Legge le pagine mancanti al passo accettato dal sito. Salva ogni dieci
    // pagine: uscendo dalla scheda non si perde quanto già letto.
    async loadProfile(state, path, order, limit) {
        var started = Date.now(), first = state.page, retried = false, known = {};
        var timed = typeof setTimeout === "function";
        for (var row of state.rows) known[row[0]] = true;
        while (state.page < state.total) {
            // Se quel che manca sta in un gruppo lo chiede insieme, altrimenti una
            // pagina alla volta. Senza timer non può regolare il passo: un gruppo e basta.
            var left = state.total - state.page, now = Date.now();
            var size = state.page === first && (left <= BURST || !timed || !limit) ? Math.min(left, BURST) : 1;
            var paths = [];
            for (var n = state.page + 1; n <= state.page + size; n++) {
                paths.push(path + "/" + n + (order === "newest" ? "" : "?sort=" + order));
            }
            var problem = null;
            for (var result of await this.readTogether(paths)) {
                if (!result) break;
                if (result.error && !result.error.empty) {
                    problem = result.error;
                    break;
                }
                // Una pagina vuota chiude l'elenco prima del totale dichiarato.
                if (result.error || !result.rows.length) {
                    state.page = state.total;
                    break;
                }
                for (var added of result.rows) {
                    if (known[added[0]]) continue;
                    known[added[0]] = true;
                    state.rows.push(added);
                }
                state.page++;
            }
            if (state.page % 10 === 0) this.saveProgress(state);
            if (problem) {
                // Il blocco del sito dura pochi secondi: un solo nuovo tentativo.
                var pause = this._pause - Date.now() + 500;
                if (problem.status !== 429 || retried || !timed || Date.now() + pause - started > limit) return problem;
                retried = true;
                await this.wait(pause);
                continue;
            }
            if (state.page >= state.total || !timed || now + size * PACE - started >= limit) break;
            await this.wait(now + size * PACE - Date.now());
        }
        return null;
    }

    pagedProfiles() {
        return !this.onTv() && this.hasApi("episodes") && this.hasApi("partialEpisodes");
    }

    profileChapter(row) {
        var details = this.hasApi("episodes");
        var parts = [row[1], row[3]];
        if (!details) parts.push(row[2]);
        // La 0.9.97 interpreta l'inizio di una data come numero di episodio:
        // tutti i video dello stesso mese finirebbero sotto una sola chiave.
        // Usa il vero numero del video solo dove non esiste l'id nativo.
        var stable = this.hasApi("stableEpisodeIds");
        if (!stable && !this.onTv()) parts.unshift("Video " + row[0]);
        var ch = {
            name: parts.filter(Boolean).join(" · ") || ("Video " + row[0]),
            url: BASE + "/video/" + row[0], thumbnailUrl: this.thumbnail(row[0]),
        };
        if (row[1]) ch.dateUpload = this.stamp(row[1]);
        if (details && row[2]) ch.duration = row[2];
        if (stable) ch.id = "lcr:" + row[0];
        return ch;
    }

    async profilePage(path, order, page, total) {
        var started = Date.now();
        var address = path + (page > 1 ? "/" + page : "") + (order === "newest" ? "" : "?sort=" + order);
        var doc = await this.page(address);
        var cards = this.rows(doc).filter(function (r) { return !!r.id; });
        var pages = /(\d+)\D+(\d+)/.exec(this.text(doc.selectFirst("small")));
        var count = pages ? Number(pages[2]) : 0;
        if (pages && (Number(pages[1]) !== page || count < page)) {
            throw new Error("LiveCamRips: pagina del profilo diversa da quella richiesta. Aggiorna il profilo.");
        }
        var box = doc.selectFirst("div.jc-caption");
        if (!cards.length && (page > 1 || count > 1 || (box && box.outerHtml))) {
            throw new Error("Non riesco a leggere i video del profilo LiveCamRips.");
        }
        return {
            doc: doc, first: cards[0], started: started, total: count || total || 1,
            rows: cards.map(function (r) { return [r.id, r.date, r.duration, r.site, r.category]; }),
        };
    }

    // Il numero di pagina dell'app può essere diverso da quello del sito
    // dopo un aggiornamento. Il cursore contiene solo numeri e l'ordine.
    profileCursor(key, cursor) {
        var match = /^(\d+:[a-z]+):(\d{1,7}):(\d{1,7}):(\d{1,16})(?::(\d+))?$/.exec(String(cursor || ""));
        if (!match || match[1] !== key) return null;
        var next = Number(match[2]), total = Number(match[3]);
        if (next < 2 || next > total + (match[5] ? 1 : 0)) return null;
        return { next: next, total: total, started: Number(match[4]), head: match[5] || "" };
    }

    episodePage(key, page, batch, chapters, previous) {
        var order = key.split(":")[1];
        var canResume = this.hasApi("episodesAutoContinue", 139) && this.hasApi("episodeResume", 139) &&
            typeof mangayomi.episodeResume === "function";
        // Il caricamento automatico dell'app ordina per data. Le due
        // classifiche per visite e apprezzamenti mantengono l'ordine del sito.
        var automatic = canResume && (order === "newest" || order === "oldest");
        var head = page === 1 ? batch.rows[0] && batch.rows[0][0] : previous && previous.head;
        var done = page;
        if (automatic && page === 1 && previous && previous.head === head && previous.total === batch.total) {
            done = previous.next - 1;
        }
        var more = chapters.length > 0 && done < batch.total;
        var parts = [key, done + 1, batch.total, batch.started];
        if (canResume && head) parts.push(head);
        var result = {
            episodes: chapters, hasNextPage: more, partial: more,
            cursor: more || (automatic && head) ? parts.join(":") : "",
            pagesDone: done, pagesTotal: more ? batch.total : done,
        };
        if (automatic) {
            result.autoContinue = true;
            result.oldestFirst = order === "oldest";
            result.nextDelayMs = Math.max(PACE, 1200 - (Date.now() - batch.started));
        }
        if (canResume && page === 1) result.resumeCursor = result.cursor;
        return result;
    }

    // La scheda e la pagina 1 possono essere richieste da due istanze JS distinte.
    // Condividi solo l'elenco appena letto, mai l'HTML o gli URL del lettore.
    rememberProfilePage(key, result) {
        this._firstPage = { key: key, result: result, until: Date.now() + 15000 };
        if (this.hasApi("cache")) {
            try { mangayomi.cache.set("first:" + key, JSON.stringify(result), 15000); } catch (e) {}
        }
    }

    async getEpisodes(url, page, cursor) {
        if (!this.pagedProfiles()) return null;
        var path = this.local(String(url || "").split(/[?#]/)[0].replace(/\/$/, ""));
        var model = this.modelPath(path);
        if (!model) return null; // Un singolo video usa la scheda già restituita.
        var order = this.order(), key = model[2] + ":" + order;
        page = Number(page || 1);
        if (page === 1 && !cursor) {
            var first = this._firstPage;
            if (first && first.key === key && first.until > Date.now()) return first.result;
            if (this.hasApi("cache")) {
                try {
                    var saved = JSON.parse(mangayomi.cache.get("first:" + key) || "null");
                    if (saved && Array.isArray(saved.episodes)) return saved;
                } catch (e) {}
            }
        }
        var previous = null;
        if (page !== 1 || cursor) {
            previous = this.profileCursor(key, cursor);
            if (!previous || previous.next > previous.total ||
                (!previous.head && page !== 1 && previous.next !== page)) {
                throw new Error("LiveCamRips: aggiorna il profilo per riprendere con l’ordine scelto.");
            }
            page = previous.next;
            var wait = PACE - (Date.now() - previous.started);
            if (wait > 0 && wait <= PACE && typeof setTimeout === "function") await this.wait(wait);
        }
        var batch = await this.profilePage(model[1], order, page, previous ? previous.total : 1);
        var chapters = batch.rows.map(this.profileChapter, this);
        return this.episodePage(key, page, batch, chapters, previous);
    }

    async profile(path, id, order, url) {
        var batch = await this.profilePage(path, order, 1);
        var first = batch.rows, total = batch.total;
        var key = id + ":" + order;
        var paged = this.pagedProfiles();
        var state = paged ? null : this.progress(key, first, total, order);
        // Solo l'app classica ha bisogno del caricamento a blocchi e del suo salvataggio.
        var limit = paged || this.fastLoad() ? 0 : state ? 120000 : 60000;
        if (!state) {
            state = { key: key, first: first.length ? first[0][0] : "", since: Date.now(), total: total, page: 1, rows: first.slice() };
        }
        var problem = !paged && total > 1 ? await this.loadProfile(state, path, order, limit) : null;
        if (!paged && total > 1) this.saveProgress(state);
        var seen = {}, labels = [], chapters = [];
        for (var row of state.rows) {
            if (!row[0] || seen[row[0]]) continue;
            seen[row[0]] = true;
            // Le categorie prendono il nome che hanno nel filtro Sezione.
            var section = SECTIONS.find(function (pair) { return pair[0] === "/category/" + row[4]; });
            for (var label of [row[3], section ? section[1] : row[4]]) {
                if (label && labels.indexOf(label) < 0) labels.push(label);
            }
            chapters.push(this.profileChapter(row));
        }
        var lines = [chapters.length + " video"];
        var firstPage;
        if (paged) {
            var resume = this.hasApi("episodeResume", 139) && typeof mangayomi.episodeResume === "function"
                ? this.profileCursor(key, mangayomi.episodeResume(url)) : null;
            firstPage = this.episodePage(key, 1, batch, chapters, resume);
            this.rememberProfilePage(key, firstPage);
            if (total > 1 && chapters.length) lines[0] = "Profilo · " + total + " pagine";
        } else if (state.page < total) {
            lines[0] += " su circa " + total * first.length;
            lines.push("Aggiorna la scheda per caricare gli altri: riprende da qui.");
        }
        if (problem) lines.push("Mi sono fermato a pagina " + state.page + " di " + total + ". " + String(problem.message || problem));
        var card = this.profileCard(batch.doc, path, id, batch.first);
        var detail = {
            name: card.name, link: card.link, author: card.name, imageUrl: card.imageUrl,
            description: lines.join("\n"), genre: labels, status: 0, chapters: chapters,
        };
        if (paged) {
            detail.kind = "profile";
            // La scheda comprende già gli episodi: non occorre rileggere
            // la prima pagina se la richiesta successiva usa un altro isolate.
            if (this.hasApi("episodeResume", 139)) detail.episodePage = firstPage;
        }
        return detail;
    }

    async getDetail(url) {
        var path = this.local(String(url || "").split(/[?#]/)[0].replace(/\/$/, ""));
        var video = /^\/video\/(\d+)$/.exec(path);
        if (video) return this.singleVideo(path, video[1]);
        var model = this.modelPath(path);
        if (!model) throw new Error("Indirizzo della scheda LiveCamRips non riconosciuto.");
        var order = this.order(), key = model[2] + ":" + order;
        if (this._profiles[key]) return this._profiles[key];
        var task = this.profile(model[1], model[2], order, url);
        this._profiles[key] = task;
        try {
            return await task;
        } finally {
            delete this._profiles[key];
        }
    }

    vidaraPlayer(embedUrl) {
        // Riconosce anche il secondo dominio pubblicato da Vidara, senza ripetere le richieste.
        var target = /^(https:\/\/(?:www\.)?(vidara\.to|vidara\.so|streamix\.so|stmix\.io|ogbnequ\.store))(\/[^?#\s]*)/i.exec(embedUrl);
        if (!target) return null;
        var mirror = /^(streamix\.so|stmix\.io)$/i.test(target[2]);
        var code = target[3].match(/^\/(?:(?:e|v)\/)?([A-Za-z0-9]+)\/?$/);
        if (!code) return null;
        return {
            name: "Vidara", origin: target[1], filecode: code[1],
            endpoint: target[1] + (mirror ? "/ajax/stream" : "/api/stream"),
            cdn: /(?:^|\.)(?:s1q2105\.com|97bf1\.com|vidara\.to|vidara\.so|streamix\.so|stmix\.io)$/i,
        };
    }

    // Solo file dichiarati dal lettore: non modificare percorso, estensione o query.
    preferredSource(values, player) {
        var hls = "";
        for (var value of values) {
            if (typeof value !== "string") continue;
            var url = this.mediaUrl(value, player);
            var path = url.split(/[?#]/)[0];
            if (/\.mp4$/i.test(path)) return url;
            if (!hls && /\.m3u8$/i.test(path)) hls = url;
        }
        return hls;
    }

    async vidaraSource(embedUrl, player) {
        var headers = this.getHeaders(embedUrl);
        headers["Origin"] = player.origin;
        headers["Content-Type"] = "application/json";
        headers["Accept"] = "application/json";
        headers["X-Requested-With"] = "XMLHttpRequest";
        var payload = JSON.stringify({ filecode: player.filecode, device: "desktop" });
        var response = await this.request(player.endpoint, headers, player.name, payload);
        var data;
        try {
            data = JSON.parse(response);
        } catch (e) {
            throw new Error("Vidara: risposta JSON non valida.");
        }
        return this.preferredSource([data && data.streaming_url, data && data.file], player);
    }

    player(frame) {
        if (/^https:\/\/(?:mdzsmutpcvykb\.net|mxdrop\.st)\/e\//i.test(frame)) {
            // Il primo dominio risponde con un reindirizzamento a mxdrop.st.
            return { name: "MixDrop", origin: "https://mxdrop.st", cdn: /\.mxcontent\.net$/i };
        }
        if (/^https:\/\/uqload\.vc\/embed-/i.test(frame)) {
            return { name: "Uqload", origin: "https://uqload.vc", cdn: /\.uqload\.vc$/i };
        }
        if (/^https:\/\/streamcash\.to\/embed\//i.test(frame)) {
            return { name: "Streamcash", origin: "https://streamcash.to", cdn: /^cdn\.streamcash\.to$/i };
        }
        var ab = /^https:\/\/abstream\.to\/(?:embed-)?([A-Za-z0-9_-]+)(?:\.html)?(?:[?#].*)?$/i.exec(frame);
        if (ab) {
            return {
                name: "ABStream", origin: "https://abstream.to", cdn: /\.streambucket\.xyz$/i,
                embed: "https://abstream.to/embed-" + ab[1] + ".html",
            };
        }
        return this.vidaraPlayer(frame);
    }

    notPlayable(frame) {
        if (!frame) return "LiveCamRips non ha fornito un lettore per questo video.";
        return "Lettore LiveCamRips non supportato.";
    }

    // I due lettori usano un dizionario di parole per la configurazione.
    // Si leggono soltanto i dati, senza eseguire JavaScript proveniente dalla pagina.
    playerData(html, field) {
        var scripts = html.match(/<script\b[^>]*>[\s\S]*?<\/script>/gi) || [];
        for (var script of scripts) {
            if (script.indexOf(field) < 0 || script.indexOf(".split('|')") < 0) continue;
            var m = script.match(/\}\('([\s\S]*?)',(10|36),(\d+),'([^']*)'\.split\('\|'\)/);
            if (!m) continue;
            var radix = Number(m[2]);
            var words = m[4].split("|");
            if (words.length !== Number(m[3])) continue;
            var tokens = radix === 10 ? /\b\d+\b/g : /\b[a-z0-9]+\b/g;
            return m[1].replace(tokens, function (token) {
                var n = parseInt(token, radix);
                return n < words.length && n.toString(radix) === token && words[n] ? words[n] : token;
            });
        }
        return "";
    }

    b64(str) {
        var abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var out = "", bits = 0, val = 0;
        for (var i = 0; i < str.length && str.charAt(i) !== "="; i++) {
            val = (val << 6) | abc.indexOf(str.charAt(i));
            bits += 6;
            if (bits >= 8) {
                bits -= 8;
                out += String.fromCharCode((val >> bits) & 255);
            }
        }
        return out;
    }

    mediaUrl(value, player, parent) {
        var url = String(value || "").trim();
        if (!url) return "";
        if (url.indexOf("//") === 0) url = "https:" + url;
        if (parent && !/^https?:\/\//i.test(url)) {
            var base = parent.split(/[?#]/)[0];
            var origin = (base.match(/^https:\/\/[^/]+/) || [])[0];
            if (!origin) return "";
            url = url.charAt(0) === "/" ? origin + url : base.slice(0, base.lastIndexOf("/") + 1) + url;
        }
        var host = (url.match(/^https:\/\/([a-z0-9.-]+)\//i) || [])[1];
        if (!host || !player.cdn.test(host) || /[\s\\]/.test(url)) return "";
        return url;
    }

    source(html, player) {
        var data, m;
        if (player.name === "MixDrop") {
            data = this.playerData(html, "wurl");
            m = data.match(/MDCore\.wurl\s*=\s*"([^"]+)"/);
        } else if (player.name === "Streamcash") {
            m = html.match(/window\.__PCr\s*=\s*['"]([a-zA-Z0-9+/=]+)['"]/);
            if (!m) return "";
            try {
                return this.mediaUrl(JSON.parse(this.b64(m[1])).src, player);
            } catch (e) {
                return "";
            }
        } else {
            if (/Video is processing now|Conversion stage:/i.test(html)) {
                throw new Error(player.name + ": video in conversione. Riprova più tardi.");
            }
            if (/File is no longer available|File not found/i.test(html)) {
                throw new Error(player.name + ": il video risulta scaduto o rimosso.");
            }
            data = player.name === "Uqload" ? this.playerData(html, "sources") : html;
            // Le tracce di sottotitoli e gli annunci non sono sorgenti video.
            var sources = data.match(/\bsources\s*:\s*\[([\s\S]*?)\]/i);
            if (!sources) return "";
            var fields = /\bfile\s*:\s*["']([^"']+)["']/gi;
            var urls = [];
            while ((m = fields.exec(sources[1])) !== null) {
                urls.push(m[1]);
            }
            return this.preferredSource(urls, player);
        }
        return this.preferredSource([m && m[1]], player);
    }

    variants(master, src, player) {
        var audios = {}, out = [];
        var rows = master.split(/\r?\n/), i;
        for (i = 0; i < rows.length; i++) {
            if (rows[i].indexOf("#EXT-X-MEDIA:") !== 0 || !/TYPE=AUDIO/.test(rows[i])) continue;
            var group = (rows[i].match(/GROUP-ID="([^"]+)"/) || [])[1];
            var uri = (rows[i].match(/URI="([^"]+)"/) || [])[1];
            if (group && uri && (!audios[group] || /DEFAULT=YES/.test(rows[i]))) {
                audios[group] = this.mediaUrl(uri, player, src);
            }
        }
        for (i = 0; i < rows.length - 1; i++) {
            var info = rows[i].trim();
            if (info.indexOf("#EXT-X-STREAM-INF:") !== 0) continue;
            var next = rows[i + 1].trim();
            if (!next || next.charAt(0) === "#") continue;
            var media = this.mediaUrl(next, player, src);
            if (!media) continue;
            var audio = (info.match(/AUDIO="([^"]+)"/) || [])[1];
            out.push({
                url: media,
                height: Number((info.match(/RESOLUTION=\d+x(\d+)/) || [])[1]) || 0,
                bandwidth: Number((info.match(/\bBANDWIDTH=(\d+)/) || [])[1]) || 0,
                fps: Number((info.match(/FRAME-RATE=([\d.]+)/) || [])[1]) || 0,
                audio: audio && audios[audio],
            });
        }
        out.sort(function (a, b) {
            return b.height - a.height || b.fps - a.fps || b.bandwidth - a.bandwidth;
        });
        return out;
    }

    async getVideoList(url) {
        var path = this.local(String(url || "").split(/[?#]/)[0].replace(/\/$/, ""));
        if (!/^\/video\/\d+$/.test(path)) throw new Error("Seleziona un video di LiveCamRips.");
        var info = await this.videoPage(path);
        var player = this.player(info.frame);
        if (!player) throw new Error(this.notPlayable(info.frame));
        var src, headers;
        if (player.name === "Vidara") {
            src = await this.vidaraSource(info.frame, player);
            headers = this.getHeaders(info.frame);
        } else {
            var html = await this.request(player.embed || info.frame, this.getHeaders(), player.name);
            src = this.source(html, player);
            headers = this.getHeaders(player.origin + "/");
        }
        if (!src) throw new Error(player.name + ": nessun file MP4 o flusso HLS disponibile.");
        headers["Origin"] = player.origin;
        var pathMedia = src.split(/[?#]/)[0];
        if (/\.mp4$/i.test(pathMedia)) {
            return [{ url: src, originalUrl: src, quality: player.name + " · MP4", headers: headers }];
        }
        if (!/\.m3u8$/i.test(pathMedia)) throw new Error(player.name + ": formato video non riconosciuto.");

        // L'estensione legge solo la master. La riproduzione e le richieste dei
        // segmenti spettano al lettore nativo di Mangayomi.
        var playlist = (await this.request(src, headers, player.name)).trim();
        if (playlist.indexOf("#EXTM3U") !== 0) throw new Error(player.name + ": playlist HLS non valida.");
        var variants = this.variants(playlist, src, player);
        if (!variants.length && /#EXTINF:/.test(playlist)) {
            return [{ url: src, originalUrl: src, quality: player.name + " · HLS", headers: headers }];
        }
        if (!variants.length) throw new Error(player.name + ": nessuna qualità video disponibile.");
        var result = [], seen = {};
        for (var v of variants) {
            if (seen[v.url]) continue;
            seen[v.url] = true;
            var label = v.height ? v.height + "p" : "HLS";
            var item = { url: v.url, originalUrl: v.url, quality: label + " · " + player.name, headers: headers };
            if (v.audio) item.audios = [{ file: v.audio, label: "Audio" }];
            result.push(item);
            if (this.onTv() && player.name !== "Vidara") break;
        }
        return result;
    }

    getFilterList() {
        var options = function (pairs) {
            return pairs.map(function (p) {
                return { type_name: "SelectOption", name: p[1], value: p[0] };
            });
        };
        var initials = [["", "Usa la sezione"], ["0", "#"]];
        for (var letter of "ABCDEFGHIJKLMNOPQRSTUVWXYZ") initials.push([letter, letter]);
        return [
            {
                type_name: "HeaderFilter",
                name: this.pagedProfiles() ? "Cerca un nome o #tag, oppure scegli una sezione o un’iniziale." :
                    "Ogni copertina è un profilo, anche nella ricerca e nelle sezioni. Aprila per vedere i video, aggiorna la scheda per caricarne altri. Cerca un nome o #tag, oppure scegli una sezione o un’iniziale.",
            },
            { type_name: "SelectFilter", name: "Sezione", state: 2, values: options(SECTIONS) },
            { type_name: "SelectFilter", name: "Iniziale del profilo", state: 0, values: options(initials) },
        ];
    }

    getSourcePreferences() {
        var preferences = [{
            key: ORDER_KEY,
            listPreference: {
                title: "Ordine dei video nei profili",
                summary: "Usa l’ordine scelto per tutte le pagine del profilo.",
                valueIndex: 0,
                entries: ["Più recenti prima", "Più vecchi prima", "Più visti", "Più apprezzati"],
                entryValues: ORDERS,
            },
        }, {
            key: LOAD_KEY,
            listPreference: {
                title: "Caricamento dei profili",
                summary: "Il sito accetta poche pagine alla volta. Completo attende fino a un minuto e legge circa 1.000 video, Veloce circa 190 per volta.",
                valueIndex: 0,
                entries: ["Completo", "Veloce"],
                entryValues: ["full", "fast"],
            },
        }];
        return this.pagedProfiles() ? preferences.slice(0, 1) : preferences;
    }
}
''',
    ),
  ),
  7720431957: (
    url: 'https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/src/stripchat.js',
    official: {
      'f0ac6d74275b3877c8c101ef0e9963c2cb93e7d50526c24d7f7dff026129d5c0',
      'e0cf047cccc93348ffb3c2ce772559d885817c5fdde552c11512512f6a08c2b3',
      'bf003b43b16837ec93d9011d3672ed0650a19537179b8f44eb6b7e80454fe006',
    },
    preview: (
      version: '1.3.29',
      code: r'''const mangayomiSources = [
    {
        "name": "Stripchat",
        "lang": "en",
        "baseUrl": "https://stripchat.com",
        "apiUrl": "",
        "iconUrl": "https://www.google.com/s2/favicons?sz=64&domain=stripchat.com",
        "typeSource": "single",
        "isNsfw": true,
        "itemType": 1,
        "version": "1.3.29",
        "dateFormat": "",
        "dateFormatLocale": "",
        "pkgPath": "anime/src/it/stripchat.js",
    },
];

// La lista Popolari usa l’API partner. Un rifiuto del servizio o una
// verifica esplicita vanno mostrati alla persona, senza cambiare host
// né sostituire i risultati con un elenco diverso.
//   GET https://go.stripchat.com/api/models?limit=60&offset=…&tag=girls/milfs&isNew=true
// Il primo file del video contiene righe «#EXT-X-MOUFLON» (indicazioni che il player
// ignora); i pezzi del video sono mp4 normali, non cifrati (provato il 10/11/2026).
const BASE = "https://stripchat.com";
const VERSION = mangayomiSources[0].version;
const API = "https://go.stripchat.com/api/models";
const FRONT = "https://stripchat.com/api/front/models";
const PER_PAGE = 60;
const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1";

const GENDERS = [
    ["girls", "Ragazze"],
    ["couples", "Coppie"],
    ["trans", "Trans"],
    ["men", "Uomini"],
];

// Categorie provate (10/11/2026): tag=girls/<nome> cambia davvero l'elenco.
// Ignorate dal sito: featured / recommended («In evidenza» = ordine normale
// dell'elenco, cioè Popolari), hd, stockings.
const CATEGORIES = [
    ["", "Tutte"],
    ["outdoor", "All'aperto"],
    ["mobile", "Da telefono"],
    ["vr", "VR"],
    ["interactive-toys", "Giocattoli interattivi"],
    ["lovense", "Lovense"],
    ["cam2cam", "Cam2cam"],
    ["cheapest-privates", "Privati economici"],
    ["milfs", "MILF"],
    ["mature", "Mature"],
    ["granny", "Over 60"],
    ["asian", "Asiatiche"],
    ["latin", "Latine"],
    ["ebony", "Ebony"],
    ["white", "Bianche"],
    ["blondes", "Bionde"],
    ["brunettes", "More"],
    ["redheads", "Rosse"],
    ["big-tits", "Tette grandi"],
    ["small-tits", "Tette piccole"],
    ["big-ass", "Sedere grande"],
    ["curvy", "Curvy"],
    ["bbw", "BBW"],
    ["athletic", "Atletiche"],
    ["petite", "Minute"],
    ["hairy", "Pelose"],
    ["tattoos", "Tatuate"],
    ["piercings", "Piercing"],
    ["glasses", "Con gli occhiali"],
    ["lingerie", "Lingerie"],
    ["cosplay", "Cosplay"],
    ["office", "Ufficio"],
    ["shower", "Doccia"],
    ["oil-show", "Show con l'olio"],
    ["dancing", "Balli"],
    ["striptease", "Striptease"],
    ["smoking", "Fumo"],
    ["foot-fetish", "Piedi"],
    ["masturbation", "Masturbazione"],
    ["fingering", "Ditalino"],
    ["dildo-or-vibrator", "Dildo e vibratori"],
    ["squirt", "Squirt"],
    ["blowjob", "Pompini"],
    ["deepthroat", "Deepthroat"],
    ["anal", "Anal"],
    ["double-penetration", "Doppia penetrazione"],
    ["fisting", "Fisting"],
    ["ahegao", "Ahegao"],
    ["spanking", "Sculacciate"],
    ["bdsm", "BDSM"],
    ["roleplay", "Giochi di ruolo"],
    ["lesbians", "Lesbiche"],
    ["group-sex", "Sesso di gruppo"],
];

// Paesi provati: tag=girls/<paese> dà davvero modelle di quel Paese o lingua.
// Non si combina con la Categoria (due etichette insieme: il sito le ignora).
const COUNTRIES = [
    ["", "Tutti"],
    ["italian", "Italiane"],
    ["spanish", "Spagnole"],
    ["french", "Francesi"],
    ["german", "Tedesche"],
    ["romanian", "Rumene"],
    ["russian", "Russe"],
    ["ukrainian", "Ucraine"],
    ["colombian", "Colombiane"],
    ["brazilian", "Brasiliane"],
    ["american", "Americane"],
    ["japanese", "Giapponesi"],
    ["chinese", "Cinesi"],
    ["indian", "Indiane"],
    ["arab", "Arabe"],
];

// Slug dei filtri → id che /api/front/models accetta in filterGroupTags.
// Quelli non in mappa restano sull'API partner (lì il campo presets manca).
const TAG_IDS = {
    milfs: "ageMilf", mature: "ageMature", granny: "ageOld",
    asian: "ethnicityAsian", latin: "ethnicityLatino", ebony: "ethnicityEbony",
    white: "ethnicityWhite", indian: "ethnicityIndian", arab: "ethnicityMiddleEastern",
    blondes: "hairColorBlonde", brunettes: "hairColorBrown", redheads: "hairColorRed",
    petite: "bodyTypePetite", athletic: "bodyTypeAthletic", curvy: "bodyTypeCurvy", bbw: "bodyTypeBBW",
    italian: "tagLanguageItalian", spanish: "tagLanguageSpanish", french: "tagLanguageFrench",
    german: "tagLanguageGerman", romanian: "tagLanguageRomanian", russian: "tagLanguageRussian",
    ukrainian: "tagLanguageUkrainian", colombian: "tagLanguageColombian", brazilian: "tagLanguageBrazilian",
    american: "tagLanguageUSModels", japanese: "tagLanguageJapanese", chinese: "tagLanguageChinese",
    vr: "autoTagVr", mobile: "mobile", "interactive-toys": "autoTagInteractiveToy", lovense: "autoTagLovense",
    "dildo-or-vibrator": "doDildoOrVibrator",
};

const STATUS_TEXT = {
    public: "In diretta adesso",
    private: "In show privato",
    p2p: "In show privato",
    groupShow: "In show di gruppo",
    virtualPrivate: "In show privato",
    p2pVoice: "In show privato",
    idle: "Assente un momento",
    off: "Offline",
};

class DefaultExtension extends MProvider {
    hasApi(name, minBuild) {
        if (typeof mangayomi === "undefined" || !mangayomi ||
            typeof mangayomi.has !== "function" || !mangayomi.has(name)) return false;
        // Le build precedenti espongono gli stessi flag ma non tutte le correzioni.
        return !minBuild || (/^\d+$/.test(String(mangayomi.build)) && Number(mangayomi.build) >= minBuild);
    }

    filteredList(filters) {
        return this.hasApi("filtersOnLists", 135) && Array.isArray(filters) && filters.some(function (item) {
            return item && item.type_name === "SelectFilter" && Number(item.state) > 0;
        });
    }

    constructor() {
        super();
        this.client = new Client();
        // Le modelle viste nelle liste: la scheda e il video le ritrovano qui.
        this.seen = {};
    }

    getHeaders(url) {
        return { "User-Agent": UA, "Referer": BASE + "/" };
    }

    playerHeaders(user) {
        return { "Referer": BASE + "/" + user, "Origin": BASE, "User-Agent": UA };
    }

    // Il codice HTTP da solo non dimostra che sia richiesta la verifica dell'età.
    // Non copiare nell'errore né il corpo della risposta né gli URL ricevuti.
    // Una pagina normale può citare la verifica negli script o nel titolo
    // di un contenuto. Esamina solo la risposta corrente e il titolo della pagina.
    browserCheck(response, status, reason) {
        if (status && status !== 200 && status !== 403 && status !== 503) return false;
        var raw = typeof response === "string" ? response : response && response.body;
        if (raw && (typeof raw === "object" || /^\s*[\[{]/.test(raw))) return false;
        var h = response && response.headers || {};
        for (var k of Object.keys(h)) {
            if (k.toLowerCase() === "cf-mitigated") return /(?:^|,)\s*challenge\s*(?:,|$)/i.test(String(h[k]));
        }
        // Dalla 145 il client conserva il segnale del server nella risposta.
        // Un titolo o un messaggio di errore non devono aprire il browser.
        if (this.hasApi("http", 145)) return false;
        if (/cloudflare (?:verification required|browser check)|verifica cloudflare richiesta/i.test(reason || "")) return true;
        if (typeof raw !== "string" || !/^\s*</.test(raw)) return false;
        // Compatibilità con i client precedenti che potevano omettere
        // l'intestazione o restituire un errore invece della risposta.
        var start = raw.slice(0, 32768);
        var head = start.split(/<body\b|<\/head\s*>/i)[0];
        var title = /<title\b[^>]*>\s*(?:Just a moment|Un attimo|Checking your browser)[.…\s]*<\/title\s*>/i;
        return title.test(head) && (status === 403 || status === 503 ||
            /_cf_chl_opt|cf-browser-verification|challenge-platform\//.test(start));
    }

    async checkedGet(url, headers) {
        var res, failure;
        try {
            res = await this.client.get(url, headers);
        } catch (e) {
            failure = e;
            res = e && (e.response || e);
        }
        var status = Number(res && (res.statusCode || res.status)) || 0;
        var reason = String(failure && failure.message || failure || "");
        if (!status && failure) {
            var match = reason.match(/\b(?:HTTP(?:\/[\d.]+)?\s+|status(?:\s*code)?\s*[:=]?\s*)(401|403|429|451)\b/i);
            if (match) status = Number(match[1]);
        }
        var raw = res && (res.body != null ? res.body : res.data);
        var message = this.accessMessage(url, status, raw, reason);
        if (this.browserCheck(res, status, reason) && !(message && /1010|verifica dell’età/.test(message))) {
            var fromSite = url.indexOf(BASE + "/") === 0;
            var prompt = fromSite && this.hasApi("browserVerification", 139) && this.hasApi("webview") &&
                typeof Mly === "undefined" && !/^(tizen|webos)$/i.test(mangayomi.os || "");
            message = (prompt ? "NEEDS_USER_VERIFICATION " + BASE + "/ " : "") +
                (fromSite ? "Stripchat: verifica richiesta dal sito." : "Stripchat: il servizio esterno richiede una verifica.");
        }
        if (message) {
            var error = new Error(message);
            error.stripchatStop = true;
            throw error;
        }
        if (failure) throw failure;
        return res;
    }

    accessMessage(url, status, raw, reason) {
        if (status === 429) return "Stripchat: troppe richieste (HTTP 429). Riprova più tardi.";
        var partner = url.indexOf(API) === 0;
        var service = partner ? "l’API partner degli elenchi" : "il sito";
        var denied = status === 401 || status === 403 || status === 451;
        var body = typeof raw === "string" ? raw.slice(0, 200000) : "";
        if (denied && raw && typeof raw === "object") {
            try { body = JSON.stringify(raw).slice(0, 200000); } catch (e) {}
        }
        // Una configurazione disattivata o uno script presente nella pagina
        // ordinaria non sono una richiesta di verifica rivolta alla persona.
        if (/^\s*[\[{]/.test(body)) {
            if (!denied) return "";
            body = body.replace(/"[^"\n]{1,100}"\s*:\s*(?:false|null|0)\b/gi, "");
        } else if (/^\s*</.test(body)) {
            body = body.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, " ").replace(/<[^>]+>/g, " ");
        } else if (/^\s*#EXTM3U/.test(body)) {
            body = "";
        }
        if (denied && reason) body += " " + reason;
        if (status === 403 && /\berror\s*(?:code)?\s*:?\s*1010\b/i.test(body)) {
            return "Stripchat: " + service + " ha bloccato la richiesta dell’app (HTTP 403, Cloudflare 1010).";
        }
        var age = /(?:verify|confirm) your age|age[ _-]?(?:verification|gate)|verifica(?:re)? (?:dell['’]|(?:la )?(?:tua )?)et(?:à|&agrave;)/i.test(body);
        if (age || (denied && /\byoti\b|\bagekey\b|\bface ?scan\b/i.test(body))) {
            var message = "Stripchat richiede la verifica dell’età. Completala sul sito ufficiale, poi riprova.";
            if (this.hasApi("webview", 135) && this.hasApi("login") && Number(mangayomi.apiVersion) >= 4 &&
                (typeof Mly === "undefined" || !Mly || !Mly.runtime)) {
                message += " NEEDS_USER_VERIFICATION " + BASE + "/";
            }
            return message;
        }
        if (status === 401) return "Stripchat: accesso richiesto dal sito (HTTP 401).";
        if (status === 451) return "Stripchat: contenuto non disponibile per restrizioni del sito (HTTP 451).";
        if (status === 403 && /^https:\/\/(?:(?:go|it|ita)\.)?stripchat\.com\//i.test(url)) {
            return "Stripchat: " + service + " ha negato l’accesso (HTTP 403).";
        }
        return "";
    }

    async json(url) {
        var res;
        try {
            res = await this.checkedGet(url, { "Referer": BASE + "/", "Accept-Language": "it-IT,it;q=0.9,en;q=0.8" });
        } catch (e) {
            if (e && e.stripchatStop) throw e;
            try {
                res = await this.checkedGet(url, { "Referer": BASE + "/" });
            } catch (e2) {
                if (e2 && e2.stripchatStop) throw e2;
                throw new Error("Stripchat non risponde (problema di connessione). Controlla la rete e tocca Riprova.");
            }
        }
        var body = String(res.body || "");
        if (res.statusCode >= 400) throw new Error("Stripchat ha risposto con errore " + res.statusCode + ". Tocca Riprova.");
        try {
            return JSON.parse(body);
        } catch (e) {
            throw new Error("Stripchat: il server non ha restituito un elenco valido. Riprova tra poco.");
        }
    }

    pick(filters, name, fallback) {
        var value = fallback;
        (filters || []).forEach(function (f) {
            if (!f || f.type_name !== "SelectFilter" || f.name !== name) return;
            var opt = (f.values || [])[f.state || 0];
            if (opt) value = opt.value;
        });
        return value;
    }

    thumb(m) {
        // Anteprima della diretta, non l'avatar. Sul JSON della home c'è
        // snapshotTimestamp + id → https://img.doppiocdn.com/thumbs/<ts>/<id>
        // (200 image/webp, provato). I path relativi /previews/ e /avatars/ restano vuoti nell'app.
        if (m && m.id && (m.snapshotTimestamp || m.popularSnapshotTimestamp)) {
            return "https://img.doppiocdn.com/thumbs/" + (m.snapshotTimestamp || m.popularSnapshotTimestamp) + "/" + m.id;
        }
        var list = m ? [m.snapshotUrl, m.popularSnapshotUrl, m.previewUrlThumbBig, m.previewUrl, m.previewUrlThumbSmall] : [];
        for (var i = 0; i < list.length; i++) {
            if (list[i] && /^https?:/i.test(String(list[i]))) return list[i];
        }
        return "";
    }

    card(m) {
        m._at = Date.now();
        this.seen[String(m.username).toLowerCase()] = m;
        this.rememberCard(m);
        this.rememberStream(m);
        var viewers = m.viewersCount ? " · " + m.viewersCount + " spettatori" : "";
        return { name: m.username + viewers, imageUrl: this.thumb(m), link: "/" + m.username + "#id=" + m.id };
    }

    // Popolari e scheda possono avere runtime separati. Conserva solo i
    // metadati pubblici, per pochi secondi, mai autorizzazioni o indirizzi video.
    rememberCard(m) {
        if (!this.hasApi("cache") || !this.isPublicLive(m) || !/^\d+$/.test(String(m.id || ""))) return;
        var cover = this.thumb(m);
        var card = {
            id: m.id, username: m.username, status: m.status,
            viewersCount: m.viewersCount, languages: Array.isArray(m.languages) ? m.languages : [],
            snapshotUrl: /^https:\/\/[^\s?#@]+$/i.test(cover) ? cover : "",
        };
        try { mangayomi.cache.set("card:" + m.id, JSON.stringify(card), 30000); } catch (e) {}
    }

    recentCard(user) {
        if (!user.id || !this.hasApi("cache")) return null;
        try {
            var row = JSON.parse(mangayomi.cache.get("card:" + user.id) || "null");
            if (this.isPublicLive(row) && String(row.id) === user.id &&
                String(row.username).toLowerCase() === user.name.toLowerCase()) return row;
        } catch (e) {}
        return null;
    }

    // La scheda e il lettore possono avere istanze distinte. Conservo in
    // memoria solo le playlist pubbliche dell'elenco, mai URL con parametri
    // né lo stato della stanza. Lo stato si verifica prima della lettura.
    rememberStream(m) {
        if (!m || !m.id || !m.stream || !this.isPublicLive(m) || !this.hasApi("cache")) return;
        function safe(link) {
            return /^https:\/\/[a-z0-9.-]+\/[a-z0-9_./-]+\.m3u8$/i.test(link || "") ? link : "";
        }
        var stream = { url: safe(m.stream.url), urls: {} };
        var choices = m.stream.urls || {};
        for (var label of Object.keys(choices)) {
            if (/^(?:original|\d+p\d*)$/.test(label) && safe(choices[label])) stream.urls[label] = choices[label];
        }
        if (!stream.url && !Object.keys(stream.urls).length) return;
        try { mangayomi.cache.set("live:" + m.id, JSON.stringify(stream), 30000); } catch (e) {}
    }

    async publicStream(m) {
        if (m.stream && (m.stream.url || m.stream.urls)) return m.stream;
        if (!m.id || !this.isPublicLive(m)) return {};
        if (this.hasApi("cache")) {
            try {
                var cached = mangayomi.cache.get("live:" + m.id);
                if (cached) return JSON.parse(cached);
            } catch (e) {}
        }
        // Il JSON del profilo per ID dà lo stato, non l'indirizzo del video.
        // Una sola pagina pubblica. Mai selezionare una stanza diversa.
        var gender = m.gender === "male" ? "men" : (m.gender === "maleFemale" || m.gender === "females") ? "couples" : m.gender === "tranny" ? "trans" : "girls";
        var batch = await this.models(1, { gender: gender, sort: "viewersCount" });
        for (var row of batch.raw) {
            if (!row || String(row.id) !== String(m.id) || String(row.username).toLowerCase() !== String(m.username).toLowerCase()) continue;
            if (!this.isPublicLive(row)) throw new Error("Stripchat: la stanza non è più in diretta pubblica.");
            this.rememberStream(row);
            return row.stream || {};
        }
        return {};
    }

    async models(page, opts) {
        var extra = opts.country || opts.category;
        var tag = (opts.gender || "girls") + (extra ? "/" + extra : "");
        var url = API + "?limit=" + PER_PAGE + "&offset=" + ((page - 1) * PER_PAGE) + "&tag=" + encodeURIComponent(tag).replace(/%2F/g, "/");
        if (opts.isNew) url += "&isNew=true";
        if (opts.sort) url += "&sortBy=" + encodeURIComponent(opts.sort);
        var data = await this.json(url);
        var list = (data && data.models) || [];
        return { raw: list, total: (data && data.total) || 0 };
    }

    // Solo le dirette che si aprono: pubbliche e con il video. Sotto «Ragazze» il
    // sito mette anche molte coppie: si tolgono, se restano abbastanza ragazze.
    // In diretta pubblica: status public, e se il sito manda isLive/isOnline non devono
    // essere falsi. La home del sito toglie chi non ha isLive. groupShow e private no.
    roomLabel(m) {
        if (this.isPublicLive(m)) return "Diretta";
        if (!m) return "Stato non disponibile";
        var status = String(m.status || "");
        if (["private", "p2p", "virtualPrivate", "p2pVoice"].indexOf(status) >= 0) return "Privata";
        if (status === "groupShow") return "Di gruppo";
        if (status === "idle") return "In pausa";
        if (status === "ended") return "Diretta terminata";
        if (status === "off" || status === "offline" || m.isOnline === false) return "Offline";
        if (m.isLive === false) return "Non in diretta";
        return "Stato non disponibile";
    }

    isPublicLive(m) {
        if (!m || !m.username) return false;
        if (String(m.status || "") !== "public") return false;
        if (m.isLive === false || m.isOnline === false || m.isBlocked === true ||
            m.isDeleted === true || m.isApprovedModel === false) return false;
        return true;
    }

    watchable(list, gender) {
        var self = this;
        var ok = list.filter(function (m) { return self.isPublicLive(m) && m.stream && m.stream.url; });
        if (gender === "girls") {
            var girls = ok.filter(function (m) { return !m.gender || m.gender === "female"; });
            if (girls.length >= 10) ok = girls;
        }
        return ok;
    }

    // presets assente → si tiene. Se c'è, serve almeno 720 (720p, 960p, 1080p, anche 60).
    offersHd(m) {
        var list = m && (m.presets || (m.broadcastSettings && m.broadcastSettings.presets));
        if (!list) return true;
        var best = 0;
        for (var i = 0; i < list.length; i++) {
            var n = parseInt(String(list[i]), 10) || 0;
            if (n > best) best = n;
        }
        return best >= 720;
    }

    withStream(m) {
        if (m && m.hlsPlaylist && (!m.stream || !m.stream.url)) m.stream = { url: m.hlsPlaylist };
        return m;
    }

    primaryTag(gender) {
        if (gender === "men" || gender === "couples" || gender === "trans") return gender;
        return "girls";
    }

    // stripchat.com ovunque. ita solo se stripchat.com non risponde.
    async apiFirst(path, refererPath) {
        var hosts = [BASE, "https://ita.stripchat.com"];
        var last = null;
        for (var i = 0; i < hosts.length; i++) {
            try {
                var res = await this.apiJson(hosts[i] + path, {
                    "Referer": hosts[i] + (refererPath || "/"),
                    "Accept": "application/json, text/plain, */*",
                    "Accept-Language": "it-IT,it;q=0.9,en;q=0.8",
                });
                if (res && res.status < 500 && (res.data || res.status >= 400)) return res;
                last = res;
            } catch (e) { if (e && e.stripchatStop) throw e; }
        }
        return last || { status: 0, data: null, body: "" };
    }

    // Una pagina di /api/front/models (ha presets). null = il filtro non è accettato.
    async frontBatch(offset, opts, sort) {
        var slug = (opts && (opts.country || opts.category)) || "";
        if (opts && opts.isNew && !slug) slug = "new";
        var tagId = slug === "new" ? "autoTagNew" : TAG_IDS[slug];
        if (slug && !tagId) return null;
        var path = "/api/front/models?limit=" + PER_PAGE + "&offset=" + offset + "&primaryTag=" + this.primaryTag(opts && opts.gender);
        if (tagId) path += "&filterGroupTags=" + encodeURIComponent(JSON.stringify([[tagId]]));
        if (sort) path += "&sortBy=" + encodeURIComponent(sort);
        var res = await this.apiFirst(path, "/");
        if (!res.data || !res.data.models) return null;
        if (tagId && !res.data.models.length && !(res.data.filteredCount > 0)) return null;
        var total = res.data.filteredCount || res.data.totalCount || 0;
        return { raw: res.data.models, more: offset + res.data.models.length < total && res.data.models.length >= PER_PAGE };
    }

    // Riempie una pagina dell'app con stanze HD, chiedendo altre pagine API se il filtro ne toglie troppe.
    async fillFront(page, opts, sort) {
        var key = [opts && opts.gender, opts && opts.category, opts && opts.country, opts && opts.isNew, sort].join("|");
        if (!this._buckets) this._buckets = {};
        if (page === 1 || !this._buckets[key]) this._buckets[key] = { items: [], api: 0, more: true, miss: false };
        var bucket = this._buckets[key];
        var need = page * PER_PAGE;
        var guard = 0;
        while (bucket.items.length < need && bucket.more && guard < 8) {
            guard++;
            var batch;
            try {
                batch = await this.frontBatch(bucket.api * PER_PAGE, opts, sort);
                bucket.api++;
            } catch (e) {
                if (e && e.stripchatStop) throw e;
                bucket.more = false;
                bucket.miss = true;
                break;
            }
            if (!batch) {
                bucket.more = false;
                bucket.miss = true;
                break;
            }
            if (!batch.raw.length) {
                bucket.more = false;
                break;
            }
            var seen = {};
            bucket.items.forEach(function (m) { seen[m.id || m.username] = 1; });
            var self = this;
            var hd = [];
            batch.raw.forEach(function (m) {
                if (!self.offersHd(m)) return;
                self.withStream(m);
                hd.push(m);
            });
            this.watchable(hd, (opts && opts.gender) || "").forEach(function (m) {
                var id = m.id || m.username;
                if (seen[id]) return;
                seen[id] = 1;
                bucket.items.push(m);
            });
            bucket.more = batch.more;
        }
        if (bucket.miss && !bucket.items.length) return null;
        var slice = bucket.items.slice((page - 1) * PER_PAGE, page * PER_PAGE);
        return {
            list: slice.map(function (m) { return this.card(m); }, this),
            hasNextPage: bucket.items.length > page * PER_PAGE || (bucket.more && slice.length > 0),
        };
    }

    async page(page, opts) {
        page = Math.max(1, parseInt(page, 10) || 1);
        var self = this;
        var r, lastPage = page;
        // Ragazze senza Paese/Categoria: il sito mescola molte coppie. Due pagine del
        // sito per ogni pagina dell'app, così dopo averle tolte restano ~40 ragazze.
        if ((opts.gender || "girls") === "girls" && !opts.country && !opts.category) {
            lastPage = page * 2 - 1;
            r = await this.models(lastPage, opts);
            r.last = r.raw.length;
            if (r.last === PER_PAGE && (!r.total || lastPage * PER_PAGE < r.total)) {
                lastPage++;
                var more = await this.models(lastPage, opts);
                r = { raw: r.raw.concat(more.raw), total: more.total || r.total, last: more.raw.length };
            }
        } else {
            r = await this.models(page, opts);
            r.last = r.raw.length;
        }
        var seenIds = {};
        var cards = this.watchable(r.raw, opts.gender || "girls").filter(function (m) {
            if (seenIds[m.id]) return false;
            seenIds[m.id] = true;
            return true;
        }).map(function (m) { return self.card(m); });
        return { list: cards, hasNextPage: r.last >= PER_PAGE && (!r.total || lastPage * PER_PAGE < r.total) };
    }

    guestCard(session) {
        if (session && session.user) return null;
        var host = ((session && session.origin) || "https://ita.stripchat.com").replace("https://", "");
        return {
            name: "Ospite · " + VERSION + " · " + host + " · user=no",
            imageUrl: "",
            link: "/#ospite",
        };
    }

    diagText(session, where) {
        var host = ((session && session.origin) || "https://ita.stripchat.com").replace("https://", "");
        var who = session && session.user ? "sì" : "no";
        return (where ? where + ": " : "") + "Stripchat " + VERSION + " · " + host + " · user=" + who + ".";
    }

    withDiag(result, page) {
        if (!result || page !== 1) return result;
        var note = this.guestCard(this._session);
        if (!note) return result;
        return { list: [note].concat(result.list || []), hasNextPage: !!result.hasNextPage };
    }

    // Popolare = le ragazze in diretta con più spettatori, dalla più seguita.
    // L'API pubblica (go.stripchat.com) ordina da sola con sortBy=viewersCount.
    async getPopular(page, filters) {
        if (this.filteredList(filters)) return this.search("", page, filters);
        return this.page(page, { gender: "girls", sort: "viewersCount" });
    }

    async getLatestUpdates(page, filters) {
        if (this.filteredList(filters)) return this.search("", page, filters);
        // «I consigli di oggi per te»: filterGroupTags [["recommended"]] e
        // sortBy=recommendedScore. Se non arriva, niente altro elenco.
        if (page === 1 && this._session && !this._session.user) this._session = null;
        var tips = await this.fillRecommended(page);
        if (tips && (tips.list.length || page > 1)) return tips;
        throw new Error(this.diagText(this._session, "Più recente") + " I consigli di oggi non sono arrivati. Non mostro un altro elenco.");
    }

    v2HomeUrl(origin, topLimit) {
        return origin + "/api/front/v2/models?primaryTag=girls&limit=24&topLimit=" + topLimit
            + "&favoritesLimit=24&msBlock=true&byw=false&flags=0&rcmGrp=A&rbCnGr=true&iem=true"
            + "&decMb=true&dmv=false&ctryTop=true&mlfv=false&rectf=false&iig=true&sac=true&nic=true&shFv=true";
    }

    async featuredModels(topLimit) {
        var session = await this.ensureSession();
        var origins = [];
        if (session && session.origin) origins.push(session.origin);
        ["https://ita.stripchat.com", BASE].forEach(function (host) {
            if (origins.indexOf(host) === -1) origins.push(host);
        });
        var last = "vuoto";
        for (var i = 0; i < origins.length; i++) {
            var res;
            try {
                res = await this.apiJson(this.v2HomeUrl(origins[i], topLimit), this.sessionHeaders(origins[i], session, origins[i] + "/"));
            } catch (e) {
                if (e && e.stripchatStop) throw e;
                last = "nessuna risposta";
                continue;
            }
            if (!res.data) {
                last = "HTTP " + res.status;
                continue;
            }
            var blocks = res.data.blocks || [];
            for (var j = 0; j < blocks.length; j++) {
                if (blocks[j] && blocks[j].id === "topStreamsModels" && (blocks[j].models || []).length) return blocks[j].models;
            }
            last = "senza topStreamsModels";
        }
        throw new Error("Popolare: blocco in evidenza assente (" + last + ").");
    }

    // Nel blocco in evidenza si tiene l'ordine del sito. Il filtro ≥720p
    // toglieva le prime stanze (spesso solo 480p) e faceva salire modelle
    // molto più in basso, che sembravano un altro elenco.
    keepFeatured(m) {
        if (!m || !m.username) return false;
        if (m.status && String(m.status) !== "public") return false;
        if (m.isLive === false || m.isOnline === false) return false;
        this.withStream(m);
        return true;
    }

    keepListed(m) {
        if (!this.isPublicLive(m) || !this.offersHd(m)) return false;
        this.withStream(m);
        return true;
    }

    async fillFeatured(page) {
        if (!this._feat) this._feat = { items: [], got: 0, more: true };
        var need = page * PER_PAGE;
        var guard = 0;
        while (this._feat.items.length < need && this._feat.more && guard < 8) {
            guard++;
            var top = 61 + (guard - 1) * 60;
            var models = await this.featuredModels(top);
            if (guard > 1 && models.length <= this._feat.got) {
                this._feat.more = false;
                break;
            }
            this._feat.got = models.length;
            var items = [];
            var seen = {};
            var self = this;
            models.forEach(function (m) {
                var id = m && (m.id || m.username);
                if (!id || seen[id] || !self.keepFeatured(m)) return;
                seen[id] = 1;
                items.push(m);
            });
            this._feat.items = items;
            if (models.length < top) this._feat.more = false;
        }
        var slice = this._feat.items.slice((page - 1) * PER_PAGE, page * PER_PAGE);
        return {
            list: slice.map(function (m) { return this.card(m); }, this),
            hasNextPage: this._feat.items.length > page * PER_PAGE || this._feat.more,
        };
    }

    async fillRecommended(page) {
        var session = await this.ensureSession();
        var key = "recommended";
        if (!this._buckets) this._buckets = {};
        if (page === 1 || !this._buckets[key]) this._buckets[key] = { items: [], api: 0, more: true, miss: false };
        var bucket = this._buckets[key];
        var need = page * PER_PAGE;
        var flags = "&userRole=user&nic=true&rcmGrp=A&rbCnGr=true&iem=true&decMb=true&dmv=false&ctryTop=true&mlfv=false&rectf=false&iig=true&sac=true";
        var origins = [];
        if (session && session.origin) origins.push(session.origin);
        ["https://ita.stripchat.com", BASE].forEach(function (host) {
            if (origins.indexOf(host) === -1) origins.push(host);
        });
        var guard = 0;
        while (bucket.items.length < need && bucket.more && guard < 8) {
            guard++;
            var offset = bucket.api * PER_PAGE;
            var path = "/api/front/models?limit=60&offset=" + offset + "&primaryTag=girls&filterGroupTags="
                + encodeURIComponent("[[\"recommended\"]]") + "&sortBy=recommendedScore" + flags;
            var res = null;
            for (var i = 0; i < origins.length; i++) {
                try {
                    res = await this.apiJson(origins[i] + path, this.sessionHeaders(origins[i], session, origins[i] + "/girls/recommended"));
                } catch (e) {
                    if (e && e.stripchatStop) throw e;
                    res = null;
                }
                if (res && res.data && res.data.models) break;
            }
            bucket.api++;
            var models = (res && res.data && res.data.models) || [];
            if (!models.length) {
                bucket.more = false;
                if (!bucket.items.length) bucket.miss = true;
                break;
            }
            var seen = {};
            bucket.items.forEach(function (m) { seen[m.id || m.username] = 1; });
            var self = this;
            models.forEach(function (m) {
                var id = m && (m.id || m.username);
                if (!id || seen[id] || !self.keepFeatured(m)) return;
                seen[id] = 1;
                bucket.items.push(m);
            });
            var total = (res.data.filteredCount || res.data.totalCount || 0);
            bucket.more = offset + models.length < total && models.length >= 60;
        }
        if (bucket.miss && !bucket.items.length) return null;
        var slice = bucket.items.slice((page - 1) * PER_PAGE, page * PER_PAGE);
        return {
            list: slice.map(function (m) { return this.card(m); }, this),
            hasNextPage: bucket.items.length > page * PER_PAGE || (bucket.more && slice.length > 0),
        };
    }

    async search(query, page, filters) {
        var text = String(query || "").trim();
        var link = text.match(/stripchat\.com\/([A-Za-z0-9_-]+)/i);
        if (link) text = link[1];
        var show = this.pick(filters, "Mostra", "");
        if (show === "fav" || show === "fav_all") return this.favorites(page, show === "fav_all");
        var opts = {
            gender: this.pick(filters, "Genere", "girls"),
            category: this.pick(filters, "Categoria", ""),
            country: this.pick(filters, "Paese", ""),
            isNew: show === "new",
        };
        if (!text) {
            var listed = await this.fillFront(page, opts, "stripRanking").catch(function (e) {
                if (e && e.stripchatStop) throw e;
                return null;
            });
            if (listed && (listed.list.length || page > 1)) return listed;
            return this.page(page, opts);
        }
        // Il sito cerca con /api/front/v4/models/search/suggestion?query=
        // (provato: DianaGlow_ è il primo risultato, status public).
        if (page > 1) return { list: [], hasNextPage: false };
        if (Array.from(text).length < 2) throw new Error("Scrivi almeno 2 lettere.");
        if (this._session && !this._session.user) this._session = null;
        var session = await this.ensureSession();
        var origins = [];
        if (session && session.origin) origins.push(session.origin);
        ["https://ita.stripchat.com", BASE].forEach(function (host) {
            if (origins.indexOf(host) === -1) origins.push(host);
        });
        var tag = this.primaryTag(opts.gender);
        var path = "/api/front/v4/models/search/suggestion?query=" + encodeURIComponent(text) + "&primaryTag=" + tag + "&limit=60";
        var res = null;
        var last = "nessuna risposta";
        for (var i = 0; i < origins.length; i++) {
            try {
                res = await this.apiJson(origins[i] + path, this.sessionHeaders(origins[i], session, origins[i] + "/search/" + encodeURIComponent(text)));
            } catch (e) {
                if (e && e.stripchatStop) throw e;
                res = null;
                last = "nessuna risposta";
                continue;
            }
            if (res && res.data && res.data.models) { last = ""; break; }
            last = res ? "HTTP " + res.status : "nessuna risposta";
            res = null;
        }
        if (!res || !res.data) throw new Error(this.diagText(session, "Ricerca") + " La ricerca non ha risposto (" + last + ").");
        var models = res.data.models || [];
        if (!models.length) throw new Error(this.diagText(session, "Ricerca") + " Nessun risultato per «" + text + "».");
        var self = this;
        var hits = models.map(function (m) {
            if (!m || !m.username) return null;
            self.withStream(m);
            var c = self.card(m);
            if (self.hasApi("episodes")) {
                if (!self.isPublicLive(m)) c.name = m.username + " · " + self.roomLabel(m);
            } else if (!self.keepFeatured(m)) {
                var label = STATUS_TEXT[m.status] || "Non in diretta";
                c.name = m.username + " · " + label;
            }
            return c;
        }).filter(function (c) { return !!c; });
        if (!hits.length) throw new Error(this.diagText(session, "Ricerca") + " Nessun risultato per «" + text + "».");
        return { list: hits, hasNextPage: false };
    }

    user(url) {
        var raw = String(url || "");
        var id = (raw.match(/#id=(\d+)/) || ["", ""])[1];
        var name = (raw.split("#")[0].split("?")[0].match(/([A-Za-z0-9_-]+)\/?$/) || ["", ""])[1];
        return { name: name, id: id };
    }

    // Lo stato delle dirette può cambiare fra l'apertura della scheda e il tocco.
    async model(u, playback) {
        if (!u.name) throw new Error("Link di Stripchat non riconosciuto.");
        var key = u.name.toLowerCase();
        var known = this.seen[key];
        if (known && (!u.id || String(known.id) === u.id) &&
            Date.now() - (known._at || 0) < (playback ? 5000 : 30000)) return known;
        var fresh = await this.frontByName(u.name, u.id);
        if (!fresh || (u.id && String(fresh.id) !== u.id)) return null;
        fresh._at = Date.now();
        this.seen[key] = fresh;
        return fresh;
    }

    async frontByName(name, id) {
        if (!name) return null;
        // La ricerca per nome può dare 200 con models:null e totalCount:0
        // anche per una diretta in corso. Nelle schede c'è già l'ID esatto.
        var exact = /^\d+$/.test(String(id || ""));
        var path = exact ? "/api/front/models/" + id :
            "/api/front/v4/models/search/group/username?query=" + encodeURIComponent(name) + "&primaryTag=girls&limit=8";
        var res = await this.apiFirst(path, "/");
        if (res.status === 429) throw new Error("Stripchat: troppe richieste (HTTP 429). Riprova più tardi.");
        if (res.status === 404 || res.status === 410) return null;
        if (res.status >= 400) throw new Error("Stripchat: impossibile leggere la stanza (HTTP " + res.status + ").");
        var data = res.data;
        if (!data) {
            if (!res.status) throw new Error("Stripchat: il servizio delle stanze non risponde.");
            throw new Error("Stripchat: il sito ha risposto con " + (/^\s*</.test(res.body || "") ?
                "una pagina HTML" : "dati non leggibili") + " invece dello stato della stanza.");
        }
        if (!exact && data.models === null && data.totalCount === 0) return null;
        var rows = exact && data.id && data.username ? [data] : data.models;
        if (!Array.isArray(rows)) throw new Error("Stripchat: formato dello stato della stanza non riconosciuto.");
        var key = String(name).toLowerCase();
        for (var m of rows) {
            if (!m || String(m.username).toLowerCase() !== key || (exact && String(m.id) !== String(id))) continue;
            if (m.isBlocked || m.isApprovedModel === false) throw new Error("Stripchat: accesso alla stanza non consentito.");
            if (m.isDeleted) return null;
            return this.withStream(m);
        }
        return null;
    }

    // Il sito ha anche ita.stripchat.com, ed è lì che resta la Webview dopo il
    // login: Mangayomi tiene i cookie dell'ultimo indirizzo visitato e toglie
    // quelli dell'altro, quindi login (e Cloudflare) valgono su uno solo dei due.
    // Si provano tutti e due e si ricorda quello che funziona.
    // Preferiti e home: prima stripchat.com (baseUrl, Webview e API). ita solo se non risponde.
    siteHosts() {
        var all = [BASE, "https://ita.stripchat.com"];
        var first = this._site;
        if (first && all.indexOf(first) !== -1 && first !== BASE) {
            return [BASE, first];
        }
        return all;
    }

    // window.__PRELOADED_STATE__ = {…} della pagina: l'oggetto preso contando
    // le graffe (dopo può esserci «;» o altro codice nello stesso <script>).
    preloadedState(body) {
        this._stateError = "";
        // Il nome compare anche nel codice della pagina («"__PRELOADED_STATE__" in
        // window»): serve il punto in cui gli viene dato il valore.
        var re = /__PRELOADED_STATE__["']?\]?\s*=(?!=)\s*/g, m, start = -1;
        while ((m = re.exec(body)) !== null) {
            var after = body.slice(re.lastIndex, re.lastIndex + 12);
            if (after.charAt(0) === "{") { start = re.lastIndex; break; }
            var jp = after.match(/^JSON\.parse\(\s*(["'])/);
            if (jp) {
                var q = jp[1], k = re.lastIndex + jp[0].length, str = "";
                while (k < body.length && body.charAt(k) !== q) {
                    if (body.charAt(k) === "\\") { str += body.substr(k, 2); k += 2; } else { str += body.charAt(k); k++; }
                }
                try { return JSON.parse(JSON.parse('"' + str.replace(/\\'/g, "'").replace(/^"|([^\\])"/g, '$1\\"') + '"')); } catch (e) {
                    this._stateError = "stato JSON.parse non leggibile";
                    return null;
                }
            }
        }
        if (start === -1) {
            this._stateError = "stato senza valore nella pagina";
            return null;
        }
        var depth = 0, inStr = false, esc = false;
        for (var j = start; j < body.length; j++) {
            var ch = body.charAt(j);
            if (inStr) {
                if (esc) esc = false;
                else if (ch === "\\") esc = true;
                else if (ch === '"') inStr = false;
            } else if (ch === '"') inStr = true;
            else if (ch === "{") depth++;
            else if (ch === "}" && --depth === 0) {
                var raw = body.slice(start, j + 1);
                try { return JSON.parse(raw); } catch (e) {}
                // Oggetto JavaScript, non JSON puro: i valori tipici del codice minimizzato.
                try {
                    return JSON.parse(this.jsToJson(raw));
                } catch (e2) {
                    this._stateError = "stato non leggibile (" + String(e2.message || e2).slice(0, 40) + ")";
                    return null;
                }
            }
        }
        return null;
    }

    // Oggetto JavaScript del codice minimizzato → JSON: nomi senza virgolette,
    // stringhe con apici singoli, !0/!1, undefined e void 0.
    jsToJson(raw) {
        var out = "", i = 0, n = raw.length;
        while (i < n) {
            var ch = raw.charAt(i);
            if (ch === '"' || ch === "'") {
                var q = ch, j = i + 1, str = "";
                while (j < n && raw.charAt(j) !== q) {
                    if (raw.charAt(j) === "\\") { str += raw.substr(j, 2); j += 2; continue; }
                    str += raw.charAt(j) === '"' ? '\\"' : raw.charAt(j);
                    j++;
                }
                if (q === "'") str = str.replace(/\\'/g, "'");
                out += '"' + str + '"';
                i = j + 1;
                continue;
            }
            var word = raw.slice(i).match(/^[A-Za-z_$][\w$]*/);
            if (word) {
                var w = word[0], rest = raw.slice(i + w.length).match(/^\s*:/);
                if (rest && /[{,]\s*$/.test(out)) out += '"' + w + '"';
                else if (w === "undefined") out += "null";
                else if (w === "void" && /^\s+0/.test(raw.slice(i + 4))) { out += "null"; i = i + 4 + raw.slice(i + 4).match(/^\s+0/)[0].length; continue; }
                else out += w;
                i += w.length;
                continue;
            }
            if (ch === "!" && (raw.charAt(i + 1) === "0" || raw.charAt(i + 1) === "1")) {
                out += raw.charAt(i + 1) === "0" ? "true" : "false";
                i += 2;
                continue;
            }
            out += ch;
            i++;
        }
        return out;
    }

    // Come il sito descrive chi sta guardando, per capire perché il login non si vede.
    userInfo(d) {
        var u = d.user;
        var keys = Object.keys(d).slice(0, 10).join(",");
        if (!u || typeof u !== "object") return "chiavi: " + keys;
        var me = u.user || u.me || u.current || u;
        var info = function (o) {
            return "id=" + (o && o.id !== undefined ? (o.id ? "sì" : String(o.id)) : "no") + " username=" + (o && o.username ? "sì" : "no") + " isGuest=" + (o ? String(o.isGuest) : "-") + (o && o.isLogged !== undefined ? " isLogged=" + o.isLogged : "");
        };
        return "user{" + Object.keys(u).slice(0, 12).join(",") + "} " + info(me) + " — chiavi: " + keys;
    }

    loggedUser(data) {
        var me = data && data.user && (data.user.user || data.user.me || data.user);
        return me && (me.id || me.username) && me.isGuest !== true ? me : null;
    }

    // L'elenco più lungo di modelle (oggetti con username e id) nei dati della pagina.
    stateModels(data, me) {
        var best = [];
        var walk = function (x, depth) {
            if (!x || typeof x !== "object" || depth > 8) return;
            if (Array.isArray(x)) {
                var models = x.filter(function (o) { return o && typeof o === "object" && o.username && o.id && (!me || o.username !== me.username); });
                if (models.length > best.length && models.length >= x.length / 2) best = models;
                x.forEach(function (o) { walk(o, depth + 1); });
                return;
            }
            Object.keys(x).forEach(function (k) { walk(x[k], depth + 1); });
        };
        walk(data, 0);
        return best;
    }

    // Pagina senza __PRELOADED_STATE__: modelle dai dati JSON sparsi nella
    // pagina («"username":"…"» con il loro id) o, in mancanza, dalle schede.
    htmlModels(body) {
        var text = body.replace(/\\"/g, '"').replace(/\\u002[fF]/g, "/");
        var out = [], seen = {};
        // Le schede hanno oggetti dentro oggetti: per ogni «"username":"…"» si
        // prende l'«"id":…» più vicino prima, nello stesso oggetto.
        var re = /["']?\busername["']?\s*:\s*["']([A-Za-z0-9_-]+)["']/g, m;
        while ((m = re.exec(text)) !== null) {
            var before = text.slice(Math.max(0, m.index - 1500), m.index);
            var ids = before.match(/["']?\bid["']?\s*:\s*\d+/g);
            var after = text.slice(m.index, m.index + 1500);
            var id = ids ? ids[ids.length - 1].match(/(\d+)$/)[1] : (after.match(/["']?\bid["']?\s*:\s*(\d+)/) || [])[1];
            if (!id || seen[m[1].toLowerCase()]) continue;
            seen[m[1].toLowerCase()] = true;
            out.push({ id: id, username: m[1], status: (after.match(/["']?\bstatus["']?\s*:\s*["'](\w+)["']/) || [])[1] });
        }
        if (out.length) return out;
        var cards = /<a\b[^>]*>/g, a;
        while ((a = cards.exec(body)) !== null) {
            if (!/class="[^"]*model[^"]*"/i.test(a[0])) continue;
            var name = (a[0].match(/href="(?:https?:\/\/[^"\/]+)?\/([A-Za-z0-9_-]{2,})"/) || [])[1];
            if (!name || seen[name.toLowerCase()] || /^(favorites|girls|couples|men|trans|login|signup|tags)$/i.test(name)) continue;
            seen[name.toLowerCase()] = true;
            out.push({ id: "", username: name });
        }
        return out;
    }

    // Per capire dove il sito mette i preferiti quando non li trovo.
    pageHints(body) {
        var title = (body.match(/<title>([^<]{0,40})/i) || ["", "senza titolo"])[1];
        var apis = {};
        (body.match(/\/api\/front\/[A-Za-z0-9_\/{}-]+/g) || []).forEach(function (x) { apis[x] = 1; });
        var globals = {};
        (body.match(/window\.__?[A-Za-z_]+__?\s*=/g) || []).forEach(function (x) { globals[x.replace(/\s*=$/, "")] = 1; });
        var bits = [];
        var as = /__PRELOADED_STATE__["']?\]?\s*=(?!=)/.exec(body);
        if (as) bits.push("valore «" + body.slice(as.index + as[0].length, as.index + as[0].length + 70).replace(/\s+/g, " ") + "»");
        else bits.push("nomi «" + (body.match(/window\.__[A-Z_]+__/g) || []).filter(function (x, i, a) { return a.indexOf(x) === i; }).slice(0, 4).join(" ") + "»");
        // Solo dove «username» ha un valore scritto (non il codice della pagina).
        var um, ure = /username["']?\s*:\s*["']/g, k = 0;
        while ((um = ure.exec(body)) !== null && k < 2) {
            bits.push("«" + body.slice(Math.max(0, um.index - 15), um.index + 30).replace(/\s+/g, " ") + "»");
            k++;
        }
        return (this._stateError ? this._stateError + ", " : "") + bits.join(" ") + " — " + title + ", " + Math.round(body.length / 1024) + "KB, username×" + (body.match(/username/g) || []).length +
            ", model-list×" + (body.match(/model-list/g) || []).length +
            (Object.keys(globals).length ? ", " + Object.keys(globals).slice(0, 4).join(" ") : "") +
            (Object.keys(apis).length ? ", " + Object.keys(apis).slice(0, 4).join(" ") : "");
    }

    // Chi è loggato, dai dati della pagina /favorites. Da ospite user è null
    // (provato il 10/11/2026 su ita.stripchat.com): i preferiti non sono schede
    // nell'HTML, il sito li chiede dopo all'API.
    viewerFrom(data) {
        var client = data && data.configV3 && data.configV3.initialClient;
        var user = client && client.user;
        if (!user || typeof user !== "object") return null;
        var id = user.id || (user.user && user.user.id);
        if (!id) return null;
        return { id: String(id), username: user.username || (user.user && user.user.username) || "" };
    }

    jwtFrom(data) {
        var client = data && data.configV3 && data.configV3.initialClient;
        var token = client && client.jwtToken;
        return typeof token === "string" ? token : "";
    }

    // Stesse intestazioni della pagina: il sito manda il token dell'accesso
    // (initialClient.jwtToken) come Authorization. Senza, l'API dei preferiti
    // risponde vuota (ospite, 200) o «invalid token» (401). Non si inventa.
    apiHeaders(origin, token, session) {
        var headers = {
            "Referer": origin + "/favorites",
            "Origin": origin,
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "it-IT,it;q=0.9,en;q=0.8",
            "User-Agent": UA,
        };
        if (token) headers.Authorization = token;
        if (session && session.origin === origin) {
            if (session.cookie) headers.Cookie = session.cookie;
            if (session.user && session.csrf) {
                headers["X-Session-CSRF"] = session.csrf;
                headers["X-Session-Verify"] = "1";
            }
            if (!token && session.jwt) headers.Authorization = session.jwt;
        }
        return headers;
    }

    async apiJson(url, headers) {
        var res = await this.checkedGet(url, headers);
        var body = String(res.body || "");
        var data = null;
        try { data = JSON.parse(body); } catch (e) {}
        return { status: res.statusCode, data: data, body: body };
    }

    // Schede dei preferiti. Senza il cookie di accesso l'API risponde 200 con
    // models vuoto (provato). Con l'accesso, le schede stanno in
    // /models/favorites; l'id utente, se c'è, si legge da config o dalla pagina.
    async favoriteModels(origin, viewer, token, page, includeOffline, session) {
        var headers = this.apiHeaders(origin, token, session);
        var offset = (page - 1) * PER_PAGE;
        var q = "offset=" + offset + "&sortBy=bestMatch&limit=60&mlfv=false";
        var listed = await this.apiJson(origin + "/api/front/models/favorites?" + q, headers);
        if (listed.status === 401 || listed.status === 403) return { auth: false, models: [], offline: [], more: false };
        var models = (listed.data && listed.data.models) || [];
        var total = (listed.data && (listed.data.totalCount || listed.data.filteredCount)) || models.length;
        var offline = [];
        if (includeOffline) {
            var off = await this.apiJson(origin + "/api/front/models/favorites/offline?" + q, headers);
            offline = (off.data && off.data.models) || [];
        }
        var auth = !!(viewer && viewer.id) || !!token;
        if (!models.length && viewer && viewer.id) {
            var idsRes = await this.apiJson(origin + "/api/front/users/" + encodeURIComponent(viewer.id) + "/favorites", headers);
            if (idsRes.status === 401 || idsRes.status === 403) return { auth: false, models: [], more: false };
            var ids = [];
            var bag = idsRes.data || {};
            var rawIds = bag.modelIds || bag.favoriteIds || bag.ids || [];
            if (Array.isArray(rawIds)) {
                rawIds.forEach(function (x) {
                    var id = x && typeof x === "object" ? (x.id || x.modelId) : x;
                    if (id) ids.push(String(id));
                });
            }
            var slice = ids.slice(offset, offset + PER_PAGE);
            if (slice.length) {
                var q = slice.map(function (id) { return "favoriteIds[]=" + encodeURIComponent(id); }).join("&");
                var batch = await this.apiJson(origin + "/api/front/models/favorites?" + q, headers);
                models = (batch.data && batch.data.models) || [];
                if (!models.length) {
                    var self = this;
                    var oneByOne = await Promise.all(slice.map(function (id) {
                        return self.apiJson(origin + "/api/front/models/" + encodeURIComponent(id), headers).catch(function (e) {
                            if (e && e.stripchatStop) throw e;
                            return { data: null };
                        });
                    }));
                    oneByOne.forEach(function (r) {
                        if (r.data && r.data.username && r.data.id) models.push(r.data);
                    });
                }
                total = ids.length;
            }
        }
        return { auth: auth, models: models, offline: offline, more: total > offset + 60 };
    }

    // Nomi dei cookie che Mangayomi ha messo sulla richiesta. I valori non si
    // leggono e non si scrivono da nessuna parte.
    cookieNames(res) {
        var headers = (res && res.request && res.request.headers) || {};
        var raw = "";
        Object.keys(headers).forEach(function (k) {
            if (String(k).toLowerCase() === "cookie") raw = String(headers[k] || "");
        });
        var names = [];
        raw.split(";").forEach(function (part) {
            var name = part.split("=")[0].trim();
            if (name && names.indexOf(name) === -1) names.push(name);
        });
        return names;
    }

    cookieSummary(names) {
        var other = names.filter(function (n) { return n.indexOf("ABTest_") !== 0; });
        var session = this.sessionCookie(names);
        var ab = names.length - other.length;
        var rest = other.filter(function (n) { return session.indexOf(n) === -1; });
        var shown = session.slice(0, 6).concat(rest.slice(0, 8));
        if (ab) shown.push("ABTest×" + ab);
        if (rest.length > 8) shown.push("+" + (rest.length - 8));
        var sess = session.length ? "sessione=" + session.join("+") : "sessione=NO";
        return names.length + " (" + sess + (shown.length ? ", " + shown.join(", ") : "") + ")";
    }

    sessionCookie(names) {
        var hits = [];
        (names || []).forEach(function (n) {
            if (n.indexOf("ABTest_") === 0) return;
            if (/session|sid$|auth|jwt/i.test(n) && hits.indexOf(n) === -1) hits.push(n);
        });
        return hits;
    }

    // Il sito, dopo i cookie, chiede /api/front/v3/config/initial: lì c'è l'utente
    // e il csrf. La pagina HTML da sola può restare «user: null» anche con il
    // nome del cookie di sessione. La Webview di Adam è su ita.stripchat.com:
    // si prova prima quello. I valori dei cookie non si scrivono da nessuna parte.
    cookieHeader(res) {
        var headers = (res && res.request && res.request.headers) || {};
        var raw = "";
        Object.keys(headers).forEach(function (k) {
            if (String(k).toLowerCase() === "cookie") raw = String(headers[k] || "");
        });
        return raw;
    }

    cookiePairs(raw) {
        var pairs = [];
        String(raw || "").split(";").forEach(function (part) {
            var t = part.trim();
            if (!t) return;
            var i = t.indexOf("=");
            if (i <= 0) return;
            pairs.push({ name: t.slice(0, i).trim(), value: t.slice(i + 1).trim() });
        });
        return pairs;
    }

    // Se lo stesso nome c'è due volte, resta l'ultimo valore non vuoto.
    packCookies(raw, onlyAuth) {
        var pairs = this.cookiePairs(raw);
        var order = [];
        var map = {};
        var dup = 0;
        pairs.forEach(function (p) {
            if (Object.prototype.hasOwnProperty.call(map, p.name)) dup++;
            else order.push(p.name);
            if (p.value || !Object.prototype.hasOwnProperty.call(map, p.name)) map[p.name] = p.value;
            if (p.value) map[p.name] = p.value;
        });
        var names = order.filter(function (n) {
            if (!map[n]) return false;
            if (!onlyAuth) return true;
            return /session|remember|csrf|family|guest|locale|cf_|clearance|firstVisit|alreadyVisited|agreement/i.test(n);
        });
        var sessionNames = this.sessionCookie(order);
        return {
            header: names.map(function (n) { return n + "=" + map[n]; }).join("; "),
            names: order,
            dup: dup,
            sessionNames: sessionNames,
            sessionPresent: sessionNames.some(function (n) { return !!map[n]; }),
            sessionEmpty: sessionNames.length > 0 && sessionNames.every(function (n) { return !map[n]; }),
            hasCsrf: order.indexOf("__Secure-csrf_token") !== -1 || order.indexOf("csrf_token") !== -1,
            hasFamily: order.indexOf("__Secure-family_id") !== -1 || order.indexOf("family_id") !== -1,
        };
    }

    readClient(data) {
        var client = data && data.initial && data.initial.client;
        if (!client && data && data.configV3) client = data.configV3.initialClient;
        var user = client && client.user;
        var id = user && (user.id || user.userId || (user.user && user.user.id));
        var dynamic = data && (data.dynamic || data.initialDynamic);
        var jwt = "";
        if (dynamic && typeof dynamic.jwtToken === "string") jwt = dynamic.jwtToken;
        else if (client && typeof client.jwtToken === "string") jwt = client.jwtToken;
        return {
            user: id ? { id: String(id), username: user.username || (user.user && user.user.username) || "" } : null,
            csrf: client && typeof client.csrfToken === "string" ? client.csrfToken : "",
            jwt: jwt,
            hasFavorites: dynamic && typeof dynamic.hasFavorites === "boolean" ? dynamic.hasFavorites : null,
        };
    }

    async getJson(url, headers) {
        var res = await this.checkedGet(url, headers);
        var body = String(res.body || "");
        var data = null;
        try { data = JSON.parse(body); } catch (e) {}
        return { status: res.statusCode, data: data, body: body, res: res };
    }

    baseHeaders(origin) {
        return {
            "Referer": origin + "/",
            "Origin": origin,
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "it-IT,it;q=0.9,en;q=0.8",
            "User-Agent": UA,
        };
    }

    // Legge la sessione senza inventare token. Prima i cookie che aggiunge l'app,
    // poi gli stessi senza doppioni vuoti, poi solo i cookie di accesso se l'header
    // intero non basta. ita prima: è l'indirizzo della Webview.
    async probeOrigin(origin) {
        var headers = this.baseHeaders(origin);
        var res;
        try {
            res = await this.getJson(origin + "/api/front/v3/config/initial", headers);
        } catch (e) {
            if (e && e.stripchatStop) throw e;
            return { origin: origin, failed: true, note: { host: origin.replace("https://", ""), status: "nessuna risposta", user: "null", jwt: "no", fav: "n.d.", cookies: "0", mode: "app", api: "" } };
        }
        var sent = this.cookieHeader(res.res);
        var packed = this.packCookies(sent, false);
        var info = this.readClient(res.data);
        var mode = "app";
        var cookie = "";
        if (!info.user && (packed.dup || packed.sessionEmpty)) {
            var again = this.packCookies(sent, false);
            if (again.header) {
                try {
                    var res2 = await this.getJson(origin + "/api/front/v3/config/initial", Object.assign({}, headers, { "Cookie": again.header }));
                    var info2 = this.readClient(res2.data);
                    if (info2.user) { info = info2; mode = "dedup"; cookie = again.header; res = res2; }
                } catch (e2) { if (e2 && e2.stripchatStop) throw e2; }
            }
        }
        if (!info.user && packed.sessionNames.length) {
            var short = this.packCookies(sent, true);
            if (short.header && short.header !== sent) {
                try {
                    var res3 = await this.getJson(origin + "/api/front/v3/config/initial", Object.assign({}, headers, { "Cookie": short.header }));
                    var info3 = this.readClient(res3.data);
                    if (info3.user) { info = info3; mode = "corti"; cookie = short.header; res = res3; }
                } catch (e3) { if (e3 && e3.stripchatStop) throw e3; }
            }
        }
        var dynHeaders = this.baseHeaders(origin);
        if (cookie) dynHeaders.Cookie = cookie;
        var dyn;
        try { dyn = await this.getJson(origin + "/api/front/v3/config/dynamic", dynHeaders); } catch (e4) {
            if (e4 && e4.stripchatStop) throw e4;
            dyn = { data: null };
        }
        var extra = this.readClient(dyn.data);
        if (!info.jwt && extra.jwt) info.jwt = extra.jwt;
        if (extra.hasFavorites !== null) info.hasFavorites = extra.hasFavorites;
        var note = {
            host: origin.replace("https://", ""),
            status: String(res.status),
            bytes: String(res.body || "").length,
            user: info.user ? "sì" : "null",
            jwt: info.jwt ? "sì" : "no",
            fav: info.hasFavorites === true ? "sì" : info.hasFavorites === false ? "no" : "n.d.",
            cookies: packed.names.length + " (sessione=" + (packed.sessionNames.length ? packed.sessionNames.slice(0, 4).join("+") : "NO")
                + (packed.sessionEmpty ? " vuoto" : packed.sessionPresent ? " presente" : "")
                + ", doppi=" + packed.dup
                + ", csrf=" + (packed.hasCsrf ? "sì" : "no")
                + ", family=" + (packed.hasFamily ? "sì" : "no") + ")",
            mode: mode,
            api: "",
        };
        if (this.browserCheck(res, Number(res.status), "")) {
            note.api = "Cloudflare";
        }
        return {
            origin: origin,
            user: info.user,
            csrf: info.csrf,
            jwt: info.jwt,
            cookie: cookie,
            hasFavorites: info.hasFavorites,
            mode: mode,
            sessionPresent: packed.sessionPresent,
            sessionEmpty: packed.sessionEmpty,
            note: note,
        };
    }

    async ensureSession() {
        if (this._session) return this._session;
        var hosts = ["https://ita.stripchat.com", BASE];
        var notes = [];
        var best = null;
        for (var i = 0; i < hosts.length; i++) {
            var probe = await this.probeOrigin(hosts[i]);
            notes.push(probe.note);
            if (!best) best = probe;
            if (probe.user) { best = probe; break; }
        }
        best.notes = notes;
        best._at = Date.now();
        if (best.user) this._session = best;
        else if (!this._session || !this._session.user) this._session = best;
        return best;
    }

    sessionHeaders(origin, session, referer) {
        var headers = this.baseHeaders(origin);
        if (referer) headers.Referer = referer;
        if (session && session.origin === origin) {
            if (session.cookie) headers.Cookie = session.cookie;
            if (session.user && session.csrf) {
                headers["X-Session-CSRF"] = session.csrf;
                headers["X-Session-Verify"] = "1";
            }
            if (session.user && session.jwt) headers.Authorization = session.jwt;
        }
        return headers;
    }

    // Preferite con l'account. Basta il login nella Webview: si leggono i cookie
    // che l'app allega e si chiede la stessa config che usa il sito.
    async favorites(page, includeOffline) {
        if (this._session && !this._session.user) this._session = null;
        var session = await this.ensureSession();
        var hosts = [];
        if (session && session.origin) hosts.push(session.origin);
        ["https://ita.stripchat.com", BASE].forEach(function (host) {
            if (hosts.indexOf(host) === -1) hosts.push(host);
        });
        var notes = (session && session.notes) ? session.notes.slice() : [];
        var found = null;
        var authed = false;
        for (var h = 0; h < hosts.length && !found; h++) {
            var origin = hosts[h];
            var note = null;
            for (var n = 0; n < notes.length; n++) if (notes[n].host === origin.replace("https://", "")) note = notes[n];
            if (!note) note = { host: origin.replace("https://", ""), status: "?", user: "null", jwt: "no", fav: "n.d.", cookies: "0", mode: "app", api: "" };
            if (note.api === "Cloudflare") continue;
            var viewer = session && session.origin === origin ? session.user : null;
            var token = session && session.origin === origin ? session.jwt : "";
            if (!viewer && session && session.origin !== origin) {
                var other = await this.probeOrigin(origin);
                viewer = other.user;
                token = other.jwt;
                if (other.user) session = other;
                note = other.note;
            }
            var got;
            try {
                got = await this.favoriteModels(origin, viewer, token, page, includeOffline, session && session.origin === origin ? session : null);
            } catch (e) {
                if (e && e.stripchatStop) throw e;
                note.api = "API muta";
                continue;
            }
            note.api = (viewer || (got && got.auth)) ? "accesso" : "ospite";
            note.user = viewer ? "sì" : "null";
            if (got.models.length || (includeOffline && got.offline && got.offline.length)) found = { origin: origin, models: got.models, offline: got.offline || [], more: got.more };
            else if (viewer || got.auth) authed = true;
        }
        if (!found) {
            var lines = notes.map(function (n) {
                return n.host + " HTTP " + n.status + ", " + (n.bytes ? Math.round(n.bytes / 1024) + "KB, " : "") + "user=" + n.user + ", jwt=" + n.jwt + ", preferiti=" + (n.fav || "n.d.") + ", cookie " + n.cookies + ", modo=" + (n.mode || "app") + (n.api ? ", " + n.api : "");
            });
            var anySession = session && (session.sessionPresent || session.sessionEmpty);
            var cf = notes.length && notes.every(function (n) { return n.api === "Cloudflare"; });
            if (notes.length && notes.every(function (n) { return n.status === "nessuna risposta"; })) {
                throw new Error("Stripchat: connessione non riuscita. Riprova tra poco.");
            }
            if (this.hasApi("webview")) {
                if (authed) throw new Error("Stripchat: nessun preferito disponibile.");
                if (cf) throw new Error("Stripchat: verifica richiesta dal sito.");
                throw new Error("Stripchat: i preferiti richiedono una sessione valida.");
            }
            if (authed) throw new Error("Preferiti Stripchat " + VERSION + ": il sito ti riconosce ma l'elenco è vuoto. " + lines.join(" | "));
            if (cf) throw new Error("Stripchat " + VERSION + " chiede una verifica (Cloudflare). Tocca Webview, aspetta la pagina, poi Riprova. " + lines.join(" | "));
            var limit = !anySession
                ? " Manca il cookie di sessione tra quelli copiati dalla Webview."
                : session.sessionEmpty
                    ? " Il cookie di sessione copiato è vuoto: un valore vecchio ha coperto quello del login. È un limite di come Mangayomi salva i cookie (solo nome=valore, senza dominio)."
                    : " Il cookie di sessione c'è, ma /api/front/v3/config/initial risponde comunque da ospite su ita e su stripchat.com. Il sito tiene anche la sessione nel localStorage della Webview: Mangayomi non la manda con le richieste dell'estensione.";
            throw new Error("Preferiti Stripchat " + VERSION + ". " + lines.join(" | ") + "." + limit);
        }
        this._site = found.origin;
        this._session = session && session.origin === found.origin ? session : this._session;
        var gotModels = found.models || [];
        var offlineModels = includeOffline ? (found.offline || []) : [];
        var more = found.more;
        var self = this;
        var seenIds = {};
        var list = [];
        gotModels.forEach(function (o) {
            if (!o || !o.username || seenIds[String(o.username).toLowerCase()]) return;
            seenIds[String(o.username).toLowerCase()] = true;
            var known = self.seen[String(o.username).toLowerCase()];
            var c = known ? self.card(known) : { name: o.username, imageUrl: self.thumb(o), link: "/" + o.username + (o.id ? "#id=" + o.id : "") };
            if (!known) self.seen[String(o.username).toLowerCase()] = Object.assign({ _at: 0 }, o);
            if (self.hasApi("episodes")) {
                var state = o.status || o.isOnline === false || o.isLive === false ? o : known || o;
                if (!self.isPublicLive(state)) c.name = o.username + " · " + self.roomLabel(state);
            } else {
                c.name = "● " + String(c.name).replace(/^● /, "");
            }
            list.push(c);
        });
        if (includeOffline) {
            offlineModels.forEach(function (o) {
                if (!o || !o.username || seenIds[String(o.username).toLowerCase()]) return;
                seenIds[String(o.username).toLowerCase()] = true;
                var known = self.seen[String(o.username).toLowerCase()];
                var c = known ? self.card(known) : { name: o.username, imageUrl: self.thumb(o), link: "/" + o.username + (o.id ? "#id=" + o.id : "") };
                if (!known) self.seen[String(o.username).toLowerCase()] = Object.assign({ _at: 0 }, o);
                if (self.hasApi("episodes")) {
                    c.name = o.username + " · " + self.roomLabel(o.status ? o : { status: "off" });
                } else {
                    c.name = String(c.name).replace(/^● /, "");
                    var label = STATUS_TEXT[o.status] || "";
                    if (label) c.name = c.name + " · " + label;
                }
                list.push(c);
            });
        }
        if (!list.length) {
            if (page > 1) return { list: [], hasNextPage: false };
            throw new Error("Nessuna delle tue preferite è in diretta adesso. Prova «Le mie preferite (anche offline)».");
        }
        return this.withDiag({ list: list, hasNextPage: !!more }, page);
    }

    // Se lo status manca, si legge da /api/front/models (status, isLive, hlsPlaylist).
    async enrichFavoriteStatus(models) {
        var pending = {};
        models.forEach(function (m) {
            if (!m || m.status) return;
            if (m.username) pending[String(m.username).toLowerCase()] = m;
            if (m.id) pending["#" + m.id] = m;
        });
        if (!Object.keys(pending).length) return;
        for (var offset = 0; offset <= 120; offset += 60) {
            var res;
            try {
                res = await this.apiFirst("/api/front/models?limit=60&offset=" + offset + "&primaryTag=girls", "/");
            } catch (e) {
                if (e && e.stripchatStop) throw e;
                break;
            }
            var list = (res.data && res.data.models) || [];
            if (!list.length) break;
            list.forEach(function (m) {
                var hit = pending["#" + m.id] || pending[String(m.username || "").toLowerCase()];
                if (!hit || hit.status) return;
                if (m.status) hit.status = m.status;
                if (hit.isLive == null) hit.isLive = m.isLive;
                if (hit.isOnline == null) hit.isOnline = m.isOnline;
                if (!hit.hlsPlaylist && m.hlsPlaylist) hit.hlsPlaylist = m.hlsPlaylist;
            });
        }
    }

    async getDetail(url) {
        var u = this.user(url);
        if (!u.name) {
            if (String(url || "").indexOf("#ospite") !== -1) {
                throw new Error("Stripchat " + VERSION + ": il sito non ha riconosciuto l'accesso. Popolare, consigli e preferiti sono quelli da ospite finché il login non arriva alle richieste.");
            }
            throw new Error("Link di Stripchat non riconosciuto.");
        }
        // Solo la scheda riutilizza la riga appena toccata. Al tocco sul
        // video il lettore verifica lo stato corrente e gli eventuali divieti.
        var m = this.recentCard(u) || await this.model(u);
        var live = this.isPublicLive(m);
        var status = m ? String(m.status || "off") : "off";
        if (status === "public" && !live) status = "off";
        var statusText = STATUS_TEXT[status] || (m ? "Non in diretta pubblica" : "Offline (o non tra le dirette più viste)");
        var native = this.hasApi("episodes"), label = this.roomLabel(m);
        var lines = [native && !live ? label : statusText];
        if (m && m.viewersCount && (live || !native)) lines.push(m.viewersCount + " spettatori");
        if (m && m.languages && m.languages.length) lines.push("Lingue: " + m.languages.join(", "));
        var image = m ? this.thumb(m) : undefined;
        var link = "/" + u.name + (m && m.id ? "#id=" + m.id : "");
        var chapter = { name: live ? "▶ Diretta" : "Diretta (" + statusText.toLowerCase() + ")", url: link };
        if (image) chapter.thumbnailUrl = image;
        if (native) {
            chapter.kind = "live";
            chapter.name = label;
        }
        if (this.hasApi("stableEpisodeIds")) chapter.id = "live:" + String(u.name).toLowerCase();
        return {
            name: u.name,
            imageUrl: image,
            link: link,
            description: lines.join(this.hasApi("episodes") ? "\n" : "\n\n"),
            genre: ["Diretta"],
            status: live ? 0 : 5,
            chapters: [chapter],
        };
    }

    async getVideoList(url) {
        var u = this.user(url);
        var m = await this.model(u, true);
        if (!this.isPublicLive(m)) {
            var status = this.hasApi("episodes") ? this.roomLabel(m) : m && m.status !== "public" ? STATUS_TEXT[m.status] : "";
            throw new Error(u.name + ": " + (status || "non in diretta pubblica").toLowerCase() + ".");
        }
        var headers = this.playerHeaders(m.username);
        var stream = await this.publicStream(m);
        var candidates = [], seen = {};
        var add = function (href, quality) {
            if (!/^https:\/\/[^/\s]+\//i.test(href || "") || seen[href]) return;
            seen[href] = true;
            var match = String(quality || "").match(/^(\d+)p(\d+)?$/);
            var score = match ? Number(match[1]) * 1000 + Number(match[2] || 0) : 0;
            candidates.push({ url: href, quality: quality || "Diretta", score: score });
        };
        var choices = stream.urls || {};
        var labels = this.cleanPresets(Object.keys(choices));
        for (var label of labels) add(choices[label], label);
        add(choices.original, "Originale");
        add(stream.url, (String(stream.url || "").match(/_(\d+p\d*)\.m3u8(?:\?|$)/i) || [])[1]);
        if (!candidates.length) {
            var info = await this.presetInfo(m);
            for (var item of info) add(item.url, item.quality);
        }
        if (!candidates.length) throw new Error("Stripchat: la stanza è pubblica, ma non indica un indirizzo video disponibile.");
        candidates.sort(function (a, b) { return b.score - a.score; });
        var out = [], errors = [], requested = {};
        for (var candidate of candidates.slice(0, 6)) {
            var choice = await this.liveTrack(candidate.url, headers, errors, requested, 0);
            if (!choice || out.some(function (v) { return v.url === choice.url; })) continue;
            out.push({ url: choice.url, originalUrl: candidate.url, quality: choice.quality || candidate.quality, headers: headers });
        }
        if (!out.length) {
            delete this.seen[String(m.username).toLowerCase()];
            if (this.hasApi("cache")) {
                try { mangayomi.cache.remove("live:" + m.id); } catch (e) {}
            }
            throw new Error("Stripchat: " + (errors[0] || "nessuna variante pubblica disponibile") + ".");
        }
        out.sort(function (a, b) { return (parseInt(b.quality, 10) || 0) - (parseInt(a.quality, 10) || 0); });
        return out;
    }

    cleanPresets(list) {
        var names = [];
        (list || []).forEach(function (name) {
            if (/^\d+p\d*$/.test(name) && names.indexOf(name) === -1) names.push(name);
        });
        names.sort(function (a, b) {
            var pa = a.match(/^(\d+)p(\d+)?$/), pb = b.match(/^(\d+)p(\d+)?$/);
            var ra = (parseInt(pa[1], 10) * 1000) + (pa[2] ? parseInt(pa[2], 10) : 0);
            var rb = (parseInt(pb[1], 10) * 1000) + (pb[2] ? parseInt(pb[2], 10) : 0);
            return rb - ra;
        });
        return names;
    }

    // Legge esclusivamente i preset pubblicati per questa diretta. La pagina
    // dichiara il modello dell'indirizzo, il dominio e il nome del flusso.
    async presetInfo(m) {
        var id = String(m.id || "");
        if (!/^\d+$/.test(id) || !this.isPublicLive(m)) return [];
        var path = "/" + encodeURIComponent(m.username);
        var url = BASE + path;
        var page;
        for (var i = 0; i < 3; i++) {
            try {
                page = await this.checkedGet(url, {
                    "Referer": BASE + "/", "User-Agent": UA,
                    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                    "Accept-Language": "it-IT,it;q=0.9,en;q=0.8",
                });
            } catch (e) {
                if (e && e.stripchatStop) throw e;
                return [];
            }
            if (!page) return [];
            if (page.statusCode === 401) {
                throw new Error("Stripchat: accesso alla stanza non consentito (HTTP " + page.statusCode + ").");
            }
            if (page.statusCode !== 301 && page.statusCode !== 302) break;
            var next = String(page.headers && (page.headers.location || page.headers.Location) || "");
            if (next === url || (next !== "https://it.stripchat.com" + path && next !== "https://ita.stripchat.com" + path)) return [];
            url = next;
        }
        if (!page || page.statusCode >= 300) return [];
        var text = String(page.body || "").replace(/\\u0022/g, '"').replace(/\\u002f|\\\//gi, "/");
        var found = text.match(/"broadcastSettings"\s*:\s*\{[\s\S]{0,900}?"presets"\s*:\s*\[([^\]]*)\]/);
        var stream = (text.match(/"streamName"\s*:\s*"?(\d+)"?/) || [])[1];
        var host = (text.match(/"hlsStreamHost"\s*:\s*"([a-z0-9.-]+)"/i) || [])[1];
        var template = (text.match(/"hlsStreamUrlTemplate"\s*:\s*"([^"]+)"/) || [])[1];
        if (!found || !host || stream !== id || !template) return [];
        if (template !== "https://edge-hls.{cdnHost}/hls/{streamName}/master/{streamName}{suffix}.m3u8") return [];
        var base = template.replace("{cdnHost}", host).replace(/\{streamName\}/g, stream);
        var presets;
        try { presets = JSON.parse("[" + found[1] + "]"); } catch (e) { return []; }
        if (!Array.isArray(presets)) return [];
        return this.cleanPresets(presets).map(function (label) {
            return { quality: label, url: base.replace("{suffix}", "_" + label) };
        });
    }

    // Il sito può dare all'account una diretta con i nomi dei pezzi nascosti
    // («#EXT-X-MOUFLON:FILE/URI» e al posto del pezzo un finto «media.mp4»):
    // il player resta a girare. Quella si scarta e resta la diretta normale.
    adPlaylist(body, url) {
        var text = String(body || "");
        var where = text + "\n" + String(url || "");
        if (/MOUFLON-ADVERT/i.test(where)) return true;
        if (/\/cpa\//i.test(where)) return true;
        if (/PLAYLIST-TYPE:\s*VOD/i.test(text)) return true;
        if (/#EXT-X-ENDLIST/i.test(text)) return true;
        return false;
    }

    // I percorsi senza slash iniziale partono dalla cartella del master,
    // non dalla radice del dominio. La query di ogni variante resta intatta.
    playlistUrl(value, base) {
        var link = String(value || "").trim();
        if (!link || /[\s\\]/.test(link)) return "";
        if (/^https?:\/\//i.test(link)) return link;
        if (/^[a-z][\w+.-]*:/i.test(link)) return "";
        var source = String(base || "").split(/[?#]/)[0];
        var match = source.match(/^(https?:)\/\/([^/]+)(\/.*)?$/i);
        if (!match) return "";
        if (link.indexOf("//") === 0) return match[1] + link;
        if (link.charAt(0) === "?") return source + link;
        var path = link.split(/[?#]/)[0];
        var query = link.slice(path.length);
        if (path.charAt(0) !== "/") path = (match[3] || "/").replace(/[^/]*$/, "") + path;
        var pieces = path.slice(1).split("/"), out = [];
        for (var part of pieces) {
            if (part === "..") out.pop();
            else if (part !== ".") out.push(part);
        }
        return match[1] + "//" + match[2] + "/" + out.join("/") + query;
    }

    // Una risposta HTTP valida non basta: il master deve portare a una
    // playlist in diretta con segmenti reali. Non si aprono chiavi o file protetti.
    async playable(url, headers) {
        return !!(await this.liveTrack(url, headers, [], {}, 0));
    }

    async liveTrack(url, headers, errors, requested, depth) {
        if (!/^https:\/\/[^/\s]+\//i.test(url) || requested[url] || Object.keys(requested).length >= 8) return null;
        requested[url] = true;
        function failed(reason) {
            errors.push(reason);
            return null;
        }
        var res;
        try {
            res = await this.checkedGet(url, headers);
        } catch (e) {
            if (e && e.stripchatStop) throw e;
            return failed("il server della diretta non risponde");
        }
        var status = Number(res && (res.statusCode || res.status)) || 0;
        if (!res || status >= 300) return failed("playlist non disponibile" + (status ? " (HTTP " + status + ")" : ""));
        var body = String(res.body || "").trim();
        var finalUrl = String(res.url || res.finalUrl || (res.request && res.request.url) || url);
        if (!/^#EXTM3U(?:\s|$)/.test(body)) return failed("il server non ha restituito una playlist HLS");
        if (this.adPlaylist(body, finalUrl) || this.adPlaylist(body, url)) return failed("diretta terminata o solo annuncio disponibile");
        if (/#EXT-X-MOUFLON:(FILE|URI)|#EXT-X-(?:SESSION-)?KEY:(?![^\r\n]*METHOD=NONE)/i.test(body)) {
            return failed("la playlist è protetta e non è riproducibile nell’app");
        }
        var rows = body.split(/\r?\n/).map(function (r) { return r.trim(); });
        var tracks = [], pending = null, master = false;
        for (var row of rows) {
            if (row.indexOf("#EXT-X-STREAM-INF:") === 0) {
                master = true;
                pending = row;
            } else if (pending && row && row.charAt(0) !== "#") {
                var next = this.playlistUrl(row, finalUrl);
                var resolution = /RESOLUTION=\d+x(\d+)/i.exec(pending);
                var rate = /\bBANDWIDTH=(\d+)/i.exec(pending);
                tracks.push({ url: next, height: resolution ? Number(resolution[1]) : 0, rate: rate ? Number(rate[1]) : 0 });
                pending = null;
            }
        }
        if (master) {
            if (depth || !tracks.length) return failed("la playlist non contiene una variante valida");
            tracks.sort(function (a, b) { return b.height - a.height || b.rate - a.rate; });
            for (var track of tracks) {
                var video = await this.liveTrack(track.url, headers, errors, requested, depth + 1);
                if (video) {
                    if (track.height) video.quality = track.height + "p";
                    return video;
                }
            }
            return null;
        }
        if (!/#EXTINF:/.test(body)) return failed("la diretta non ha ancora segmenti video");
        var segs = rows.filter(function (l) { return l && l.charAt(0) !== "#"; });
        if (!segs.length || segs.some(function (l) { return /(^|\/)media\.mp4(\?|$)/.test(l); })) {
            return failed("la playlist non espone i segmenti della diretta");
        }
        var id = (String(url).match(/\/(\d{5,})\//) || [])[1];
        var self = this;
        if (id && !segs.some(function (l) { return self.playlistUrl(l, finalUrl).indexOf(id) !== -1; })) {
            return failed("la playlist non corrisponde alla stanza richiesta");
        }
        return { url: url };
    }

    getFilterList() {
        var options = function (pairs) {
            return pairs.map(function (p) { return { type_name: "SelectOption", name: p[1], value: p[0] }; });
        };
        return [
            {
                type_name: "HeaderFilter",
                name: this.hasApi("webview")
                    ? "Il Paese ha priorità sulla categoria. I preferiti richiedono l’accesso."
                    : "Solo dirette che si aprono. Paese e Categoria non si combinano: se scegli un Paese vale quello. «Le mie preferite» vuole il login: tocca Webview e accedi a Stripchat.",
            },
            { type_name: "SelectFilter", name: "Genere", state: 0, values: options(GENDERS) },
            { type_name: "SelectFilter", name: "Paese", state: 0, values: options(COUNTRIES) },
            { type_name: "SelectFilter", name: "Categoria", state: 0, values: options(CATEGORIES) },
            {
                type_name: "SelectFilter",
                name: "Mostra",
                state: 0,
                values: options([
                    ["", "Tutte"],
                    ["new", "Solo nuove"],
                    ["fav", "Le mie preferite (account)"],
                    ["fav_all", "Le mie preferite (anche offline)"],
                ]),
            },
        ];
    }

    getSourcePreferences() {
        return [];
    }
}
''',
    ),
  ),
  9284011657: (
    url: 'https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/src/xchina.js',
    official: {
      '6bfe1b5ffb6f067cd7112c1ed39f3e3b67668616cbcd47631b81baf35f115bb4',
      'd0da3eeaff8477e065b4cbf5039f1ea26ab8cfe5f644701464faf1e4178b66e9',
      '8ae2914cb7c976bd333fca0d56a4e89ff406b46b27d4fd8492f6a13a0739bb38',
    },
    preview: (
      version: '1.2.2',
      code: r'''const mangayomiSources = [
    {
        "name": "XChina",
        "id": 9284011657,
        "lang": "it",
        "baseUrl": "https://xchina.co",
        "apiUrl": "",
        "iconUrl": "https://xchina.co/assets/img/favicon.png",
        "typeSource": "single",
        "isNsfw": true,
        "hasCloudflare": true,
        "itemType": 1,
        "version": "1.2.2",
        "dateFormat": "",
        "dateFormatLocale": "",
        "pkgPath": "anime/src/it/xchina.js"
    }
];

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
const BASE = mangayomiSources[0].baseUrl;
const VIDEO_PATH = /^\/video\/([a-f0-9]{13})$/;
const PHOTO_URL = /^https:\/\/r2\.xchina\.download\/(?:[a-z0-9_-]+\/)*[a-z0-9_-]+\.(?:webp|png|jpe?g)$/i;
const WAIT_KEY = "xchina_retry_after";
// Titoli e trame in italiano con Google Translate, se la preferenza lo consente.
const LANGUAGE_KEY = "xchina_translation";
const ITALIAN_KEY = "xchina_italian";
const ITALIAN_WAIT_KEY = "xchina_italian_retry";
const TRANSLATOR = "https://translate.googleapis.com/translate_a/single?client=gtx&dt=t&dj=1";
const FOREIGN = /[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/;
// mpv riconosce solo data:// (con data: cercherebbe un file). L'opzione name
// viene ignorata, ma le versioni recenti pretendono .m3u8 prima della query.
const PLAYLIST_DATA = "data://application/vnd.apple.mpegurl;name=video.m3u8?;base64,";
const SECTIONS = [
    { value: "new", name: "Ultimi video", path: "/videos/new" },
    { value: "popular", name: "In evidenza sul sito", path: "/videos" },
    { value: "cn", name: "Produzioni cinesi", path: "/video-category/cn" },
    { value: "movie", name: "Film", path: "/video-category/movie" },
    { value: "jav", name: "AV giapponesi", path: "/video-category/jav" },
    { value: "ai", name: "Video IA", path: "/video-category/ai" },
    { value: "other", name: "Altri video", path: "/video-category/other" },
];
// Tag e serie pubblicati dal sito: [indirizzo, nome nei filtri e nella scheda,
// nome originale]. I nomi coincidono, così l'app abbina un genere al suo filtro.
const TAGS = [
    ["sub", "Sottotitoli in cinese", "中文字幕"],
    ["reduced", "Mosaico rimosso", "马赛克破解"],
    ["leak", "Versione senza mosaico", "无码流出"],
    ["vertical", "Video verticali", "竖屏"],
];
const SERIES = [
    ["21", "Madou Media", "麻豆传媒"], ["20", "Tangxin Vlog", "糖心Vlog"], ["70", "Mitao Media", "蜜桃传媒"],
    ["133", "Xingkong Media", "星空传媒"], ["8", "Banana Video", "香蕉视频"], ["120", "Tianmei Media", "天美传媒"],
    ["33", "Guodong Media", "果冻传媒"], ["18", "Xingba", "杏吧"], ["42", "Jingdong Pictures", "精东影业"],
    ["62", "Servizi di modelle", "模特私拍"], ["78", "Aidou Media", "爱豆传媒"], ["95", "Xingshijie", "性视界"],
    ["60", "ED Mosaic", ""], ["55", "PANS", ""], ["58", "Daxiang Media", "大象传媒"], ["122", "Koukou Media", "扣扣传媒"],
    ["195", "SA International", "SA国际传媒"], ["44", "Balli", "热舞"], ["54", "Dirette", "直播"], ["15", "Faphouse", ""],
    ["128", "Douyin 18+", "抖阴"], ["218", "Hulu Pictures", "葫芦影业"], ["171", "Utopia", "乌托邦"],
    ["292", "Aishen Media", "爱神传媒"], ["99", "Lebo Media", "乐播传媒"], ["38", "JVID", ""],
    ["5", "AV senza censura", "无码"], ["4", "AV con censura", "有码"],
    ["61", "Film in cinese", "华语"], ["118", "Occidentali", "欧美"], ["137", "Coreani", "韩国"], ["156", "Giapponesi", "日本"],
    ["107", "Videoclip e musical", "MV & 音乐剧"], ["169", "Serie brevi", "短剧"],
];
const ORDERS = [["", "Più recenti"], ["read", "Più visti"], ["comment", "Più commentati"], ["length", "Più lunghi"]];
// Voci della scheda del sito da riportare in italiano, nell'ordine di lettura.
const FACTS = [["片商", "Studio"], ["导演", "Regia"], ["番号", "Codice"], ["原名", "Titolo originale"]];
// Mai in elenco: titoli o serie che richiamano minori.
const MINORS = new RegExp([
    "萝莉|蘿莉|幼女|幼齿|幼齒|未成年|正太|小学生|小學生|中学生|中學生|初中生|高中生|国中生|國中生|高校生|女子高生|女子校生",
    "[初高][一二三](?:女|妹|学生|學生)|[嫩幼稚]\\S{0,2}(?:学生|學生)|\\bloli(?:ta|con)?\\b",
    "(?:^|\\D)1[0-7]\\s*[岁歲]|(?:^|[^二三四五六七八九])十[一二三四五六七]?[岁歲]",
].join("|"), "i");
// Serie di riprese diffuse o girate senza consenso: nessuna scorciatoia.
const NO_CONSENT = /门事件|素人泄露|探花/;
// Mai in elenco neppure i titoli di riprese nascoste, sottratte o ritoccate con l'IA.
const STOLEN = /偷拍|盗摄|盜攝|针孔|針孔|换脸|換臉|AI\s*(?:脱衣|脫衣|魔改)|泄露|洩露|泄密|洩密|不雅|(?:私密|私拍|视频|視頻|影片|照片|手机|手機)\S{0,4}流出|门事件|門事件|迷奸|迷姦/i;

// Le tre classifiche hanno lunghezze diverse. L'ordine per visualizzazioni
// è quello dei collegamenti «观看最多» di ogni categoria, non quello dei recenti.
function charts(sort) {
    return SECTIONS.filter(function (section) {
        return ["cn", "movie", "other"].indexOf(section.value) >= 0;
    }).map(function (section) {
        return { value: section.value, path: section.path, sort: sort, chart: true };
    });
}

class DefaultExtension extends MProvider {
    hasApi(name, minBuild) {
        if (typeof mangayomi === "undefined" || !mangayomi ||
            typeof mangayomi.has !== "function" || !mangayomi.has(name)) return false;
        // Le build precedenti espongono gli stessi flag ma non tutte le correzioni.
        return !minBuild || (/^\d+$/.test(String(mangayomi.build)) && Number(mangayomi.build) >= minBuild);
    }

    constructor() {
        super();
        this.client = new Client();
        this._pending = {};
        this._queue = Promise.resolve();
        this._paused = 0;
        this._last = null;
        this._chartSizes = {};
        this._opening = {};
        this._italian = null;
    }

    get isTV() {
        return typeof Mly !== "undefined" && !!(Mly && Mly.runtime);
    }

    get supportsLatest() {
        return true;
    }

    getHeaders(referer) {
        // Queste due intestazioni sono gestite dal browser su Tizen.
        if (this.isTV) return {};
        return { "User-Agent": UA, "Referer": referer || BASE + "/" };
    }

    text(node) {
        return String(node && node.text || "").replace(/\s+/g, " ").trim();
    }

    attr(node, name) {
        return String(node && node.attr(name) || "").trim();
    }

    relative(value) {
        var raw = String(value || "").trim();
        if (raw.indexOf(BASE + "/") === 0) return raw.slice(BASE.length);
        return /^\/(?!\/)/.test(raw) ? raw : "";
    }

    picture(value) {
        return PHOTO_URL.test(value || "") ? value : "";
    }

    errorFor(status, response) {
        var message = "Connessione non riuscita.";
        if (status === 429) {
            var headers = response && response.headers || {};
            var retry = String(headers["retry-after"] || headers["Retry-After"] || "");
            var until = /^\d+$/.test(retry) ? Date.now() + Number(retry) * 1000 : Date.parse(retry);
            this._paused = until > Date.now() ? until : Date.now() + 60000;
            try {
                new SharedPreferences().setString(WAIT_KEY, String(this._paused));
            } catch (e) {}
            message = "Troppe richieste (HTTP 429). Attendi prima di riprovare.";
        } else if (status === 401 || status === 403) {
            message = "Accesso negato (HTTP " + status + ").";
            if (!this.isTV && !this.hasApi("webview")) message += " Verifica la pagina originale in Webview.";
        } else if (status === 404 || status === 410) {
            message = "Risorsa non disponibile (HTTP " + status + ").";
        } else if (status) {
            message = "Risposta HTTP " + status + ".";
        }
        var error = new Error("XChina: " + message);
        error.status = status;
        return error;
    }

    async read(url, headers) {
        var until = this._paused;
        try {
            until = Math.max(until, Number(new SharedPreferences().getString(WAIT_KEY, "")) || 0);
        } catch (e) {}
        if (until > Date.now()) {
            throw new Error("XChina: limite HTTP 429. Riprova tra " + Math.ceil((until - Date.now()) / 1000) + " s.");
        }
        var response;
        try {
            response = await this.client.get(url, headers);
        } catch (e) {
            var failure = e && (e.response || e);
            var status = Number(failure && (failure.statusCode || failure.status)) || 0;
            var detail = String(e && e.message || e || "");
            var code = detail.match(/\b(401|403|404|410|429|503)\b/);
            if (!status && code) status = Number(code[1]);
            if (status === 429) throw this.errorFor(status, failure);
            // Un semplice 403 non identifica un controllo Cloudflare.
            if (this.browserCheck(failure, status, detail)) throw this.verification(url);
            if (/timed?\s*out|ETIMEDOUT|-1001\b/i.test(detail)) throw new Error("XChina: tempo di attesa scaduto. Riprova.");
            throw this.errorFor(status, failure);
        }
        var code = Number(response && (response.statusCode || response.status)) || 0;
        if (code === 429) throw this.errorFor(code, response);
        var body = typeof response === "string" ? response : response && response.body;
        if (this.browserCheck(response, code, "")) throw this.verification(url);
        if (typeof body === "string" && /^\s*</.test(body) && /<title\b[^>]*>\s*Verify your age\s*<\/title>/i.test(body.slice(0, 2000))) {
            throw new Error("XChina: il sito richiede la verifica dell’età. Completala sul sito ufficiale.");
        }
        if (code >= 300) throw this.errorFor(code, response);
        if (typeof body !== "string" || !body.trim()) throw new Error("XChina: risposta vuota.");
        return body;
    }

    // Una pagina normale può citare la verifica negli script o nel titolo
    // di un contenuto. Esamina solo la risposta corrente e il titolo della pagina.
    browserCheck(response, status, reason) {
        if (status && status !== 200 && status !== 403 && status !== 503) return false;
        var raw = typeof response === "string" ? response : response && response.body;
        if (raw && (typeof raw === "object" || /^\s*[\[{]/.test(raw))) return false;
        var h = response && response.headers || {};
        for (var k of Object.keys(h)) {
            if (k.toLowerCase() === "cf-mitigated") return /(?:^|,)\s*challenge\s*(?:,|$)/i.test(String(h[k]));
        }
        // Dalla 145 il client conserva il segnale del server nella risposta.
        // Un titolo o un messaggio di errore non devono aprire il browser.
        if (this.hasApi("http", 145)) return false;
        if (/cloudflare (?:verification required|browser check)|verifica cloudflare richiesta/i.test(reason || "")) return true;
        if (typeof raw !== "string" || !/^\s*</.test(raw)) return false;
        // Compatibilità con i client precedenti che potevano omettere
        // l'intestazione o restituire un errore invece della risposta.
        var start = raw.slice(0, 32768);
        var head = start.split(/<body\b|<\/head\s*>/i)[0];
        var title = /<title\b[^>]*>\s*(?:Just a moment|Un attimo|Checking your browser)[.…\s]*<\/title\s*>/i;
        return title.test(head) && (status === 403 || status === 503 ||
            /_cf_chl_opt|cf-browser-verification|challenge-platform\//.test(start));
    }

    verification(url) {
        if (this.isTV || (typeof mangayomi !== "undefined" && mangayomi && /^(tizen|webos)$/i.test(mangayomi.os || ""))) {
            return new Error("XChina: il sito richiede una verifica nel browser, non disponibile su questa TV.");
        }
        if (url && url.indexOf(BASE + "/") !== 0) return new Error("XChina: verifica richiesta dal servizio esterno.");
        if (this.hasApi("webview") && this.hasApi("browserVerification", 139)) {
            return new Error("NEEDS_USER_VERIFICATION " + BASE + "/ XChina: completa la verifica del sito.");
        }
        if (this.hasApi("webview")) return new Error("XChina: completa la verifica del sito dalla notifica dell’app, se presente, poi riprova.");
        return new Error("XChina: completa la verifica nel browser del sito e riprova.");
    }

    async waitFor(operation, step, limit) {
        // Alcuni ambienti JS non espongono i timer. In quel caso resta valido
        // il limite del client nativo. Non avviare altri tentativi allo scadere.
        // Il motore di Mangayomi ha setTimeout ma non clearTimeout: lì il timer
        // scade a vuoto, senza effetti su un'operazione già conclusa.
        if (typeof setTimeout !== "function") return operation;
        var timer;
        try {
            var deadline = new Promise(function (_, reject) {
                timer = setTimeout(function () {
                    var error = new Error("XChina: tempo scaduto durante " + step + ".");
                    error.timedOut = true;
                    reject(error);
                }, limit || 18000);
            });
            return await Promise.race([operation, deadline]);
        } finally {
            if (timer !== undefined && typeof clearTimeout === "function") clearTimeout(timer);
        }
    }

    async request(url, headers) {
        // Una sola lettura per gli accessi contemporanei. Nessun nuovo tentativo automatico.
        if (this._pending[url]) return this._pending[url];
        var self = this;
        var task = this._queue.then(function () {
            var step = url.indexOf(BASE + "/hls/key/") === 0 ? "la lettura della chiave" :
                url.indexOf(BASE + "/hls/") === 0 ? "la lettura della playlist" : "la lettura della pagina";
            return self.waitFor(self.read(url, headers), step);
        });
        this._pending[url] = task;
        this._queue = task.then(function () {}, function () {});
        try {
            return await task;
        } finally {
            delete this._pending[url];
        }
    }

    // Traduzioni già ottenute, dal testo del sito all'italiano. L'app riconosce una
    // scheda dal nome: elenco e scheda devono usare la stessa traduzione.
    translations() {
        if (!this._italian) {
            try {
                this._italian = new Map(JSON.parse(new SharedPreferences().getString(ITALIAN_KEY, "") || "[]"));
            } catch (e) {
                this._italian = new Map();
            }
        }
        return this._italian;
    }

    // Maschera solo i nomi espliciti della scheda e con confini di parola:
    // una parte di una parola cinese o coreana non è per forza un nome.
    translationLine(text, names, known) {
        if (!text || /[a-z]+:[:/]|www\.|magnet:|@|#video=|\bdata:|QZX\d+XZQ/i.test(text)) return null;
        var line = text, keep = [];
        for (var name of names || []) {
            if (typeof name !== "string" || !name || name.length > 100 || line.indexOf(name) < 0) continue;
            var literal = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
            var gap = "[^a-zA-Z0-9_\\u3040-\\u30ff\\u3400-\\u9fff\\uac00-\\ud7af]";
            line = line.replace(new RegExp("(^|" + gap + ")" + literal + "(?=$|" + gap + ")", "g"), function (_, prefix) {
                return prefix + "QZX" + keep.push(name) + "XZQ";
            });
        }
        if (known.has(text)) {
            var previous = known.get(text);
            if (typeof previous === "string" && keep.every(function (word) { return previous.indexOf(word) >= 0; })) return null;
            known.delete(text);
        }
        if (keep.length && !/[a-zA-Z\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/.test(line.replace(/QZX\d+XZQ/g, ""))) return null;
        return { line: line, keep: keep };
    }

    restoreNames(value, plan) {
        // Non mostrare mai un segnaposto se il servizio lo perde o lo duplica.
        if (!plan || !value || /<[^>]+>|[a-z]+:\/\/|magnet:/i.test(value)) return "";
        var found = new Set(), invalid = false;
        var restored = value.replace(/QZX(\d+)XZQ/gi, function (_, id) {
            var index = Number(id) - 1;
            if (!plan.keep[index] || found.has(index)) invalid = true;
            found.add(index);
            return plan.keep[index] || "";
        });
        return invalid || found.size !== plan.keep.length ? "" : restored;
    }

    // Il dizionario di traduzione contiene anche trame e note: per la ricerca
    // indicizza separatamente solo titoli e tag effettivamente visualizzati.
    titleIndex() {
        if (!this._titles) {
            try {
                this._titles = new Map(JSON.parse(new SharedPreferences().getString(ITALIAN_KEY + "_titles", "[]")));
            } catch (e) {
                this._titles = new Map();
            }
        }
        return this._titles;
    }

    rememberTitles(entries) {
        var index = this.titleIndex(), changed = false;
        for (var entry of entries) {
            var shown = entry[0], raw = entry[1];
            if (!shown || !raw || shown === raw || shown.length > 460 || raw.length > 360 ||
                /(?:https?:|www\.|magnet:|@|\n)/i.test(shown + raw)) continue;
            var key = shown.trim().replace(/\s+/g, " ").toLowerCase();
            if (index.get(key) === raw) continue;
            index.delete(key);
            index.set(key, raw);
            changed = true;
        }
        if (!changed) return;
        while (index.size > 1000) index.delete(index.keys().next().value);
        try { new SharedPreferences().setString(ITALIAN_KEY + "_titles", JSON.stringify(Array.from(index))); } catch (e) {}
    }

    translates() {
        // Se la preferenza non si legge, la scelta non è nota: nessun invio.
        try {
            return new SharedPreferences().get(LANGUAGE_KEY) !== "zh";
        } catch (e) {
            return false;
        }
    }

    // Una sola richiesta per i testi che mancano. A Google vanno solo titoli e trame
    // pubblicati dal sito, mai ricerche, indirizzi o dati del lettore.
    async translate(texts, names) {
        if (!this.translates()) return new Map();
        var known = this.translations(), prefs = new SharedPreferences(), missing = [], lines = [], size = 0;
        var plans = new Map();
        for (var text of texts) {
            if (!text || !FOREIGN.test(text) || plans.has(text)) continue;
            var plan = this.translationLine(text, names, known);
            if (!plan) continue;
            plans.set(text, plan);
            var line = "[" + (missing.length + 1) + "] " + this.phrase(plan.line);
            if (missing.length >= 150 || size + line.length > 7000) continue;
            missing.push(text);
            lines.push(line);
            size += line.length + 1;
        }
        if (!lines.length || Number(prefs.getString(ITALIAN_WAIT_KEY, "")) > Date.now()) return known;
        var rows;
        try {
            var client = new Client({ followRedirects: false, maxRedirects: 0, connectTimeout: 3, timeout: 8 });
            var headers = { "Accept": "application/json", "Content-Type": "application/x-www-form-urlencoded;charset=utf-8" };
            var body = "sl=zh-CN&tl=it&q=" + encodeURIComponent(lines.join("\n"));
            var response = await this.waitFor(client.post(TRANSLATOR, headers, body), "la traduzione", 8000);
            if (Number(response.statusCode) !== 200) throw new Error("HTTP " + response.statusCode);
            rows = JSON.parse(response.body).sentences.map(function (row) { return row.trans || ""; }).join("").trim().split(/\r?\n/);
        } catch (e) {
            // Restano i testi del sito. La pausa evita di rallentare ogni pagina e,
            // dopo un limite di Google, di prolungarne il blocco.
            var limited = /\b(?:302|403|429)\b/.test(String(e && e.message || ""));
            prefs.setString(ITALIAN_WAIT_KEY, String(Date.now() + (limited ? 900000 : 120000)));
            return known;
        }
        var pairs = this.pair(rows, missing), used = new Set(known.values());
        for (var pair of pairs) {
            var restored = this.restoreNames(pair[1], plans.get(pair[0]));
            if (!restored) continue;
            // Titoli distinti con la stessa traduzione devono restare ricercabili.
            var value = used.has(restored) ? restored + " (" + pair[0] + ")" : restored;
            used.add(value);
            known.set(pair[0], value);
        }
        if (pairs.length) prefs.setString(ITALIAN_KEY, JSON.stringify(Array.from(known).slice(-1000)));
        return known;
    }

    // Una riga per il traduttore. Gli spazi fra ideogrammi separano frasi: senza
    // punteggiatura Google unisce più titoli e a volte non ne traduce nessuno.
    phrase(text) {
        var line = text.replace(/\s+/g, " ").trim()
            .replace(/([\u3040-\u30ff\u3400-\u9fff）】』」》]) (?=[\u3040-\u30ff\u3400-\u9fff（【『「《])/g, "$1，")
            // In cinese è l'università, ma Google la rende con «liceo».
            .replace(/高校/g, "大学");
        return /[.。!！?？…~]$/.test(line) ? line : line + "。";
    }

    // Abbina le righe tradotte ai testi. Un numero fuori posto annulla tutto, perché
    // un titolo finirebbe su un altro video; se ne manca qualcuno basta la posizione.
    pair(rows, texts) {
        var pairs = [], numbered = 0;
        if (rows.length !== texts.length) return pairs;
        for (var i = 0; i < rows.length; i++) {
            var row = /^\s*(?:[\[【]\s*(\d+)\s*[\]】])?\s*(.*)$/.exec(rows[i].replace(/\u200b/g, ""));
            if (row[1] && Number(row[1]) !== i + 1) return [];
            if (row[1]) numbered++;
            var value = row[1] ? row[2] : row[2].replace(new RegExp("^" + (i + 1) + "[.)]\\s*"), "");
            // Il punto finale lo ha aggiunto phrase().
            if (!/[.。!！?？…~]\s*$/.test(texts[i])) value = value.replace(/\s*[.。]\s*$/, "");
            var left = value.match(/[\u3400-\u9fff\uac00-\ud7af]/g), before = texts[i].match(/[\u3400-\u9fff\uac00-\ud7af]/g);
            // Una riga rimasta in cinese non è una traduzione: non va ricordata.
            if (value.trim() && (left || []).length <= (before || []).length / 2) pairs.push([texts[i], value.trim()]);
        }
        return rows.length === 1 || numbered * 2 >= rows.length ? pairs : [];
    }

    async inItalian(rows) {
        var names = [], titles = [];
        for (var row of rows.list) {
            if (row.author) names.push(row.author);
            if (row.artist) names.push(row.artist);
        }
        var italian = await this.translate(rows.list.map(function (row) { return row.name; }), names);
        for (var row of rows.list) {
            var original = row.name;
            row.name = italian.get(original) || original;
            if (row.name !== original) titles.push([row.name, original]);
        }
        if (titles.length) this.rememberTitles(titles);
        return rows;
    }

    original(text) {
        if (!text || this.translations().has(text)) return text;
        var key = text.trim().replace(/\s+/g, " ").toLowerCase();
        return this.titleIndex().get(key) || text;
    }

    path(section, query, page) {
        if (query) return "/search?q=" + encodeURIComponent(query) + "&type=video" + (page > 1 ? "&page=" + page : "");
        return section.path + (page > 1 ? "/" + page : "") + (section.sort ? "?sort=" + section.sort : "");
    }

    hasNext(doc, section, query, page) {
        var target = this.path(section, query, page + 1);
        for (var anchor of doc.select("a[href]")) {
            var path = this.relative(this.attr(anchor, "href"));
            if (path === target) return true;
            if (query && path.indexOf("/search?") === 0) {
                var parts = /^\/search\?q=([^&]*)&type=video&page=(\d+)$/.exec(path);
                if (!parts || Number(parts[2]) !== page + 1) continue;
                try {
                    if (decodeURIComponent(parts[1].replace(/\+/g, " ")) === query) return true;
                } catch (e) {}
            }
        }
        return false;
    }

    async listing(page, section, query) {
        page = Math.max(1, Math.floor(Number(page) || 1));
        query = String(query || "").trim();
        var featured = !query && section.value === "popular";
        if (featured && page > 1) return { list: [], hasNextPage: false };
        var path = this.path(section, query, page);
        var html = await this.request(BASE + path, this.getHeaders());
        var doc = new Document(html);
        var root = doc.selectFirst("main");
        if (!root || !this.text(root)) throw new Error("XChina: pagina del catalogo non riconosciuta.");
        if (featured) {
            // Il riquadro della home non è paginato. Rimane nel filtro In evidenza.
            var area = null;
            for (var group of root.select("section")) {
                if (this.text(group.selectFirst("h2")) === "近期热门") {
                    area = group;
                    break;
                }
            }
            if (!area) throw new Error("XChina: sezione in evidenza non trovata.");
            root = area;
        }
        var list = [], seen = {};
        for (var a of root.select("a[href]")) {
            var href = this.relative(this.attr(a, "href"));
            if (!VIDEO_PATH.test(href) || seen[href]) continue;
            var img = a.selectFirst("img[src]");
            var name = this.attr(img, "alt") || this.text(a.selectFirst("span.mt-2"));
            // La prima etichetta sulla copertina è la serie o la categoria.
            var words = name + " " + this.text(a.selectFirst("span.cover-pill"));
            if (!name || MINORS.test(words) || STOLEN.test(words)) continue;
            var image = this.picture(this.attr(img, "src"));
            list.push({ name: name, link: BASE + href, imageUrl: image });
            seen[href] = true;
        }
        if (!list.length && !query && page === 1) throw new Error("XChina: nessuna scheda video riconosciuta.");
        var more = !!list.length && !featured && this.hasNext(doc, section, query, page);
        if (section.chart) {
            // Non accettare una prima pagina ripetuta o un ordinamento perso.
            var jump = doc.selectFirst("form[data-page-jump]");
            var count = Number(this.attr(jump, "data-total"));
            var current = Number(this.attr(jump, "data-current"));
            var first = this.relative(this.attr(jump, "data-first"));
            if (!list.length || first !== this.path(section, "", 1) || current !== page ||
                !Number.isSafeInteger(count) || count < page || more !== (page < count)) {
                throw new Error("XChina: paginazione dei più visti non riconosciuta.");
            }
            this.rememberSize(section, count);
        }
        return { list: list, hasNextPage: more };
    }

    // Mangayomi può ricreare l'estensione a ogni pagina. Qui salva solo il numero
    // di pagine pubblicato dal sito, non URL o cronologia dell'utente.
    chartSize(section) {
        var key = section.value;
        if (!this._chartSizes[key]) {
            try {
                var count = Number(new SharedPreferences().getString("xchina_pages_" + key, ""));
                if (Number.isSafeInteger(count) && count > 0) this._chartSizes[key] = count;
            } catch (e) {}
        }
        return this._chartSizes[key] || 0;
    }

    rememberSize(section, count) {
        if (this.chartSize(section) === count) return;
        this._chartSizes[section.value] = count;
        try {
            new SharedPreferences().setString("xchina_pages_" + section.value, String(count));
        } catch (e) {}
    }

    filteredList(filters) {
        return this.hasApi("filtersOnLists", 135) && Array.isArray(filters) && filters.some(function (item) {
            return item && item.type_name === "SelectFilter" && Number(item.state) > 0;
        });
    }

    async getPopular(page, filters) {
        if (this.filteredList(filters)) return this.search("", page, filters);
        return this.inItalian(await this.ranking(page, "read"));
    }

    async ranking(page, sort) {
        // Alterna una pagina intera per sezione: Cina, film, altri video.
        // Quando una classifica si esaurisce, proseguono le restanti senza salti.
        var offset = Math.max(1, Math.floor(Number(page) || 1)) - 1;
        var active = charts(sort), round = 1;
        while (active.length) {
            if (offset < active.length) {
                var rows = await this.listing(round, active[offset], "");
                var more = offset < active.length - 1 || active.some(s => this.chartSize(s) > round);
                return { list: rows.list, hasNextPage: more };
            }
            // In scorrimento normale le lunghezze sono già note. Se si salta
            // direttamente a una pagina, leggi solo le prime pagine mancanti.
            var end = Infinity;
            for (var section of active) {
                if (!this.chartSize(section)) await this.listing(1, section, "");
                end = Math.min(end, this.chartSize(section));
            }
            var rounds = Math.min(end - round + 1, Math.floor(offset / active.length));
            offset -= rounds * active.length;
            round += rounds;
            active = active.filter(s => this.chartSize(s) >= round);
        }
        return { list: [], hasNextPage: false };
    }

    async getLatestUpdates(page, filters) {
        if (this.filteredList(filters)) return this.search("", page, filters);
        return this.inItalian(await this.listing(page, SECTIONS[0], ""));
    }

    // Pagina del sito per un filtro: una sezione, una serie oppure un tag.
    place(kind, value) {
        if (kind === "tag" && TAGS.some(function (t) { return t[0] === value; })) {
            return { value: value, path: "/video-tag/" + value, sorted: true };
        }
        if (kind === "series" && SERIES.some(function (s) { return s[0] === value; })) {
            return { value: value, path: "/video-series/" + value, sorted: true };
        }
        var section = kind === "section" && SECTIONS.find(function (s) { return s.value === value; });
        if (!section) return null;
        return { value: section.value, path: section.path, sorted: section.path.indexOf("/video-category/") === 0 };
    }

    // Toccando un genere alcune versioni dell'app cercano il suo nome.
    placeNamed(text) {
        var name = String(text || "").trim().toLowerCase();
        if (!name) return null;
        for (var group of [["tag", TAGS], ["series", SERIES]]) {
            for (var entry of group[1]) {
                if (entry[1].toLowerCase() === name || entry[2].toLowerCase() === name) return this.place(group[0], entry[0]);
            }
        }
        var section = SECTIONS.find(function (s) { return s.name.toLowerCase() === name; });
        return section ? this.place("section", section.value) : null;
    }

    async search(query, page, filters) {
        return this.inItalian(await this.find(query, page, filters));
    }

    async find(query, page, filters) {
        var chosen = {};
        for (var f of filters || []) {
            if (!f || f.type_name !== "SelectFilter" || !f.values) continue;
            var option = f.values[f.state];
            if (option && option.value) chosen[f.name] = option.value;
        }
        query = String(query || "").trim();
        var target = query ? this.placeNamed(query) : this.place("tag", chosen["Tag"]) ||
            this.place("series", chosen["Serie e studi"]) || this.place("section", chosen["Sezione"]) || this.place("section", "new");
        if (!target) return this.listing(page, SECTIONS[0], this.original(query));
        var sort = ORDERS.some(function (o) { return o[0] === chosen["Ordine"]; }) ? chosen["Ordine"] : "";
        // «Ultimi video» non ha un ordine proprio sul sito: usa le classifiche.
        if (sort && target.value === "new") return this.ranking(page, sort);
        if (sort && target.sorted) target.sort = sort;
        return this.listing(page, target, "");
    }

    structuredVideo(html, id, link) {
        // Legge solo i dati JSON-LD del video corrente. Non esegue gli script del sito.
        var pattern = /<script\b[^>]*\btype=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script\s*>/gi;
        var match;
        while ((match = pattern.exec(html))) {
            var record;
            try {
                record = JSON.parse(match[1]);
            } catch (e) {
                continue;
            }
            if (!record || record["@type"] !== "VideoObject") continue;
            if (String(record.identifier) !== id || record.mainEntityOfPage !== link) continue;
            return record;
        }
        return null;
    }

    duration(value) {
        var match = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/.exec(value || "");
        if (!match || !(match[1] || match[2] || match[3])) return "";
        var hours = Number(match[1] || 0), minutes = Number(match[2] || 0), seconds = Number(match[3] || 0);
        if (seconds >= 60) return "";
        hours += Math.floor(minutes / 60);
        return (hours ? hours + ":" : "") + ("0" + minutes % 60).slice(-2) + ":" + ("0" + seconds).slice(-2);
    }

    // Categoria, serie e tag della scheda, con gli stessi nomi dei filtri.
    placement(doc) {
        var facts = {}, terms = doc.select("main dl dt"), values = doc.select("main dl dd");
        for (var i = 0; i < terms.length && i < values.length; i++) facts[this.text(terms[i])] = values[i];
        var self = this, result = { facts: facts, kinds: [], tags: [], series: "" };
        var name = function (anchor) {
            var match = /^\/video-(category|series|tag)\/([a-z0-9]+)$/.exec(self.relative(self.attr(anchor, "href")));
            var site = self.text(anchor);
            if (!match || !site || MINORS.test(site) || NO_CONSENT.test(site)) return null;
            var known = match[1] === "category" ? SECTIONS.find(function (s) { return s.value === match[2]; }) :
                (match[1] === "tag" ? TAGS : SERIES).find(function (e) { return e[0] === match[2]; });
            return { kind: match[1], name: known ? known.name || known[1] : site };
        };
        for (var anchor of facts["系列"] ? facts["系列"].select("a[href]") : []) {
            var found = name(anchor);
            if (!found) continue;
            result.kinds.push(found.name);
            if (found.kind === "series") result.series = found.name;
        }
        for (var link of doc.select('main a[href*="/video-tag/"]')) {
            var tag = name(link);
            if (tag && result.tags.indexOf(tag.name) < 0) result.tags.push(tag.name);
        }
        return result;
    }

    day(value) {
        var match = /^(\d{4})-(\d\d)-(\d\d)/.exec(value || "");
        return match ? match[3] + "/" + match[2] + "/" + match[1] : "";
    }

    facts(html, doc, data, place, cast, duration, code) {
        var lines = [];
        if (place.kinds.length) lines.push("Categoria: " + place.kinds.join(" › "));
        if (place.tags.length && !this.hasApi("episodes")) lines.push("Tag: " + place.tags.join(", "));
        if (cast.length) lines.push("Interpreti: " + cast.join(", "));
        for (var fact of FACTS) {
            var value = this.text(place.facts[fact[0]]) || (fact[1] === "Codice" ? code : "");
            if (value) lines.push(fact[1] + ": " + value);
        }
        if (duration && !this.hasApi("episodes")) lines.push("Durata: " + duration);
        // Sotto il titolo, per i film e gli AV, c'è anche la data di uscita.
        var head = /<\/h1>([\s\S]{0,900}?)<\/div>/.exec(html);
        var release = this.day((/\b\d{4}-\d\d-\d\d\b/.exec(head ? head[1].replace(/<[^>]*>/g, " ") : "") || [])[0]);
        var published = this.day(data.uploadDate);
        if (release && release !== published) lines.push("Uscita: " + release);
        if (published) lines.push("Pubblicato: " + published);
        var comments = parseInt(this.text(doc.selectFirst('main a[href="#comments"]')), 10);
        if (comments > 0) lines.push("Commenti: " + comments);
        return lines.join("\n");
    }

    // Spesso il sito riempie la descrizione con un testo automatico: non è una
    // trama e ripete i dati della scheda. I commenti degli utenti non si leggono.
    plot(data) {
        var text = typeof data.description === "string" ? data.description.trim() : "";
        return text === data.name.trim() || text.indexOf("高清在线观看") >= 0 ? "" : text;
    }

    async info(input) {
        var path = this.relative(input);
        var match = VIDEO_PATH.exec(path);
        if (!match) throw new Error("XChina: indirizzo della scheda non riconosciuto.");
        var id = match[1], link = BASE + path;
        if (this._last && this._last.url === link && this._last.until > Date.now()) return this._last;
        var html = await this.request(link, this.getHeaders());
        var data = this.structuredVideo(html, id, link);
        if (!data || typeof data.name !== "string" || !data.name.trim()) {
            throw new Error("XChina: il sito non ha restituito la scheda video richiesta.");
        }
        var doc = new Document(html);
        var player = doc.selectFirst('div[id="video-player"]');
        var image = this.picture(data.thumbnailUrl) || this.picture(this.attr(player, "data-poster"));
        var source = this.relative(this.attr(player, "data-src"));
        // L'indirizzo deve essere dichiarato dal lettore della stessa scheda.
        // Non dedurre un flusso dall'ID se il sito non lo pubblica.
        var route = /^\/hls\/([a-f0-9]{13})\/master\.m3u8$/.exec(source);
        var master = route && route[1] === id ? BASE + source : "";
        var chapters = [];
        var duration = this.duration(data.duration);
        var published = Date.parse(data.uploadDate || "");
        if (master) {
            var episode = { name: duration ? "Guarda · " + duration : "Guarda · XChina", url: link, thumbnailUrl: image };
            if (this.hasApi("episodes")) {
                episode.name = "Guarda";
                if (duration) episode.duration = duration;
            }
            if (this.hasApi("stableEpisodeIds")) episode.id = "xc:" + id;
            if (published > 0) episode.dateUpload = String(published);
            chapters.push(episode);
        }
        var cast = [];
        for (var person of Array.isArray(data.actor) ? data.actor : []) {
            var actor = person && typeof person.name === "string" ? person.name.trim() : "";
            if (actor && cast.indexOf(actor) < 0) cast.push(actor);
        }
        // Negli elenchi il codice degli AV sta sulla copertina, non nel titolo: con lo
        // stesso nome l'app riconosce la scheda già aperta o salvata.
        var name = data.name.trim(), code = this.text(doc.selectFirst("main h1 span"));
        if (code && name.indexOf(code + " ") === 0) name = name.slice(code.length).trim();
        else code = "";
        var place = this.placement(doc);
        var genre = place.kinds.concat(place.tags, cast).filter(function (name, i, all) { return name && all.indexOf(name) === i; });
        var detail = {
            name: name, link: link, imageUrl: image, author: this.text(place.facts["片商"]) || place.series || "XChina", artist: cast.join(", "),
            genre: genre.length ? genre : ["XChina"], status: 1, chapters: chapters,
        };
        this._last = {
            url: link, until: Date.now() + 30000, detail: detail, master: master,
            names: cast.concat([detail.author, this.text(place.facts["导演"])]).filter(Boolean),
            facts: this.facts(html, doc, data, place, cast, duration, code), plot: this.plot(data),
        };
        return this._last;
    }

    async getDetail(url) {
        // Solo la scheda passa dal traduttore: la riproduzione legge info().
        var page = await this.info(url), raw = page.detail;
        var names = page.names || [raw.author].concat(String(raw.artist || "").split(", "));
        var italian = await this.translate([raw.name, page.plot], names);
        var name = italian.get(raw.name) || raw.name, plot = italian.get(page.plot) || page.plot;
        if (name !== raw.name) this.rememberTitles([[name, raw.name]]);
        var notes = [page.facts, plot && "Trama: " + plot];
        if (!page.master) notes.unshift("La pagina non espone una sorgente HLS compatibile.");
        if (name !== raw.name) notes.push("Titolo sul sito: " + raw.name);
        else if (FOREIGN.test(name) && this.translates() && names.indexOf(name) < 0) {
            notes.push("Traduzione non disponibile ora. Aggiorna la scheda più tardi.");
        }
        if (!this.isTV && !this.hasApi("webview")) notes.push(page.master ? "Se il video non parte, apri Webview nella scheda per usare il lettore del sito." :
            "Apri Webview nella scheda per consultare la pagina originale.");
        return Object.assign({}, raw, { name: name, description: notes.filter(Boolean).join("\n\n") });
    }

    variantUrl(master, raw) {
        // La variante può essere relativa. Mantieni la query originale, senza
        // decodificarla né trasferirla su un altro dominio o un altro video.
        var folder = master.slice(0, master.lastIndexOf("/") + 1);
        var path = this.relative(raw);
        var url = path ? BASE + path : folder + raw.replace(/^\.\//, "");
        var name = url.slice(folder.length);
        if (url.indexOf(folder) !== 0 || url.split("?")[0] === master ||
            !/^(?:[A-Za-z0-9_-]+\/)*[A-Za-z0-9_-][A-Za-z0-9_.-]*\.m3u8(?:\?[^\s#\\]*)?$/i.test(name)) {
            throw new Error("XChina: indirizzo della traccia HLS non riconosciuto.");
        }
        return url;
    }

    choosePlaylist(body, master) {
        var playlist = String(body || "").trim();
        if (!/^#EXTM3U\b/.test(playlist)) throw new Error("XChina: il sito non ha restituito una playlist HLS.");
        var variant = "", best = null, segment = false, media = false, grouped = false;
        for (var raw of playlist.split(/\r?\n/)) {
            var line = raw.trim();
            if (!line) continue;
            if (line[0] === "#") {
                if (line.indexOf("#EXT-X-STREAM-INF:") === 0) variant = line;
                if (line.indexOf("#EXTINF:") === 0) segment = true;
                // Audio, sottotitoli o impostazioni comuni richiedono la master.
                if (/^#EXT-X-(?:MEDIA|SESSION-KEY|DEFINE):/.test(line)) grouped = true;
                continue;
            }
            if (variant) {
                var size = /\bRESOLUTION=\d+x(\d+)/i.exec(variant);
                var rate = /(?:[:,])\s*BANDWIDTH=(\d+)/i.exec(variant);
                var height = size ? Number(size[1]) : 0;
                var bandwidth = rate ? Number(rate[1]) : 0;
                if (!best || height > best.height || (height === best.height && bandwidth > best.bandwidth)) {
                    best = { ref: line, height: height, bandwidth: bandwidth };
                }
                variant = "";
            } else if (segment) {
                media = true;
                segment = false;
            }
        }
        if (!best && !media) throw new Error("XChina: playlist vuota o incompleta.");
        if (!best) return { url: master, label: "" };
        var label = best.height ? (grouped ? "Auto fino a " : "") + best.height + "p · " : "";
        // Per i video con audio incluso, consegna al lettore la traccia effettiva
        // già dichiarata dal sito, non una seconda richiesta alla stessa master.
        return { url: grouped ? master : this.variantUrl(master, best.ref), label: label };
    }

    denied(resource, status) {
        var help = this.hasApi("webview") ? "" : " Verifica la pagina in Webview.";
        var error = new Error("XChina: accesso negato " + resource + " (HTTP " + status + ")." + help);
        error.status = status;
        return error;
    }

    absolute(ref, from) {
        if (/^https:\/\/[^\s"]+$/i.test(ref)) return ref;
        if (!ref || /^[a-z][a-z0-9+.-]*:|^\/\/|[\s"\\]/i.test(ref)) {
            throw new Error("XChina: indirizzo non riconosciuto nella playlist.");
        }
        if (ref[0] === "/") return BASE + ref;
        return from.split("?")[0].replace(/[^/]*$/, "") + ref.replace(/^\.\//, "");
    }

    // Un carattere per byte: il motore dell'app non ha btoa.
    base64(bytes) {
        var abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var out = [];
        for (var i = 0; i < bytes.length; i += 3) {
            var a = bytes.charCodeAt(i), b = bytes.charCodeAt(i + 1), c = bytes.charCodeAt(i + 2);
            out.push(abc[a >> 2] + abc[(a & 3) << 4 | b >> 4] +
                (i + 1 < bytes.length ? abc[(b & 15) << 2 | c >> 6] : "=") +
                (i + 2 < bytes.length ? abc[c & 63] : "="));
        }
        return out.join("");
    }

    async readKey(url, headers) {
        if (url.indexOf(BASE + "/") !== 0) throw new Error("XChina: indirizzo della chiave non riconosciuto.");
        var key;
        try {
            key = await this.request(url, headers);
        } catch (e) {
            if (e && (e.status === 401 || e.status === 403)) throw this.denied("alla chiave del video", e.status);
            throw e;
        }
        // Sono 16 byte, che il client dell'app consegna come testo.
        if (key.length !== 16 || /[^\u0000-\u00ff]/.test(key)) throw new Error("XChina: chiave del video non valida.");
        return "data:application/octet-stream;base64," + this.base64(key);
    }

    // Il sito rilascia la chiave al client dell'estensione, ma la nega (HTTP 403)
    // al servizio HLS e al lettore dell'app, che restano in caricamento senza dire
    // perché. Qui la playlist viene completata prima di consegnarla: la chiave è
    // già dentro, gli indirizzi sono assoluti e il lettore chiede solo i segmenti.
    async completePlaylist(body, url, headers) {
        var playlist = String(body || "").trim();
        if (!/^#EXTM3U\b/.test(playlist) || !/^#EXTINF:/m.test(playlist)) {
            throw new Error("XChina: traccia HLS vuota o non riconosciuta.");
        }
        var lines = [], keys = {};
        for (var raw of playlist.split(/\r?\n/)) {
            var line = raw.trim();
            var uri = line[0] === "#" ? /\bURI="([^"]*)"/.exec(line) : null;
            if (/^#EXT-X-KEY:/.test(line) && !/\bMETHOD=NONE\b/.test(line)) {
                if (!uri || !/\bMETHOD=AES-128\b/.test(line)) throw new Error("XChina: cifratura del video non supportata.");
                var address = this.absolute(uri[1], url);
                if (!keys[address]) keys[address] = await this.readKey(address, headers);
                line = line.replace(uri[0], 'URI="' + keys[address] + '"');
            } else if (uri) {
                line = line.replace(uri[0], 'URI="' + this.absolute(uri[1], url) + '"');
            } else if (line && line[0] !== "#") {
                line = this.absolute(line, url);
            }
            lines.push(line);
        }
        // I caratteri fuori da ASCII diventano byte UTF-8 prima della codifica.
        return (lines.join("\n") + "\n").replace(/[^\u0000-\u007f]+/g, function (part) {
            return encodeURIComponent(part).replace(/%([0-9A-F]{2})/g, function (_, hex) {
                return String.fromCharCode(parseInt(hex, 16));
            });
        });
    }

    async getVideoList(url) {
        var path = this.relative(url);
        if (!VIDEO_PATH.test(path)) throw new Error("XChina: indirizzo della scheda non riconosciuto.");
        if (this._opening[path]) return this._opening[path];
        var task = this.openVideo(path);
        this._opening[path] = task;
        try {
            return await task;
        } finally {
            // Il riferimento della variante può cambiare tra due riproduzioni.
            delete this._opening[path];
        }
    }

    async openVideo(url) {
        var page = await this.info(url);
        if (!page.master) throw new Error("XChina: questa scheda non offre una sorgente HLS compatibile.");
        var master = page.master;
        var headers = { "User-Agent": UA, "Referer": page.url };
        // Su Tizen è AVPlay a leggere direttamente il master, e non accetta una
        // playlist consegnata come dati.
        if (this.isTV) return [{ url: master, originalUrl: master, quality: "HLS · XChina", headers: headers }];
        var manifest;
        try {
            manifest = await this.request(master, headers);
        } catch (e) {
            // Distingui il rifiuto della playlist da un errore successivo del
            // lettore. L'estensione non riceve le sue risposte di rete interne.
            if (e && (e.status === 401 || e.status === 403)) throw this.denied("alla playlist principale", e.status);
            throw e;
        }
        var selected = this.choosePlaylist(manifest, master), track = manifest;
        if (selected.url !== master) {
            track = await this.request(selected.url, headers);
        } else if (/^#EXT-X-STREAM-INF:/m.test(manifest)) {
            // Con audio o sottotitoli separati serve la master, letta dal lettore.
            return [{ url: master, originalUrl: master, quality: selected.label + "HLS · XChina", headers: headers }];
        }
        var playlist = await this.completePlaylist(track, selected.url, headers);
        return [{
            url: PLAYLIST_DATA + this.base64(playlist), originalUrl: selected.url,
            quality: selected.label + "XChina", headers: headers,
        }];
    }

    getFilterList() {
        var select = function (name, options) {
            return {
                type_name: "SelectFilter", name: name, state: 0,
                values: options.map(function (o) { return { type_name: "SelectOption", name: o[1], value: o[0] }; }),
            };
        };
        return [
            { type_name: "HeaderFilter", name: "Il sito non combina i filtri: vale il tag, poi la serie, poi la sezione. Le parole cercate si applicano all’intero catalogo video." },
            select("Sezione", SECTIONS.map(function (s) { return [s.value, s.name]; })),
            select("Serie e studi", [["", "Tutte"]].concat(SERIES)),
            select("Tag", [["", "Tutti"]].concat(TAGS)),
            select("Ordine", ORDERS),
        ];
    }

    getSourcePreferences() {
        return [{
            key: LANGUAGE_KEY,
            listPreference: {
                title: "Traduzione in italiano",
                summary: "Titoli e trame passano da Google Translate, che riceve quel testo. Le ricerche non vengono inviate. Dopo una modifica aggiorna la pagina.",
                valueIndex: 0,
                entries: ["Italiano · Google Translate", "Cinese originale"],
                entryValues: ["google", "zh"],
            },
        }];
    }
}

/*
# Aggiornamento 1.0.2

Il video non partiva perché il sito nega la chiave AES-128 (HTTP 403) al servizio HLS integrato e al lettore dell’app, che restano in caricamento senza mostrare l’errore. La rilascia invece al client dell’estensione, `new Client()`, con le stesse intestazioni e senza cookie.

- Su telefono e computer l’estensione legge master, variante e chiave e consegna al lettore una playlist completa come `data://`. Il lettore chiede solo i segmenti. `createHlsProxyUrl` non viene più usato. Su Tizen non cambia nulla.
- L’indirizzo deve iniziare con `data://`, altrimenti mpv cerca un file, e avere `.m3u8` prima del punto interrogativo, altrimenti le versioni recenti di FFmpeg non riconoscono la playlist.
- Provato su PC con la libreria di rete e il libmpv originali di Mangayomi 1.0.0-rc e con mpv 0.36 e FFmpeg 6.0, le versioni della libreria iOS: avvio, oltre 30 secondi, audio, salto e riapertura. Sull’iPhone il video parte, confermato da Adam con la 1.0.2.
- Dalla 1.1.0 ci sono, su sua richiesta, tutte le categorie, le serie, i tag e gli ordini del sito, e la descrizione usa i dati della scheda. Restano fuori le serie e i titoli che richiamano minori o riprese senza consenso.
- Sempre dalla 1.1.0 titoli e trame sono in italiano. Passano da Google Translate con una richiesta per pagina, poi restano salvati sul dispositivo. Dalle preferenze dell’estensione si torna al cinese. La riproduzione non aspetta mai il traduttore.

Dove l’incarico qui sotto dice altro, vale questo aggiornamento.

# Incarico: completare XChina per Mangayomi

Riprendi l’estensione esistente, non riscriverla da zero. **Voglio premere “Guarda” e vedere il video nel lettore interno di Mangayomi su iPhone.** Nel lettore del sito il video parte; in Mangayomi vedevo copertina e scheda, ma al tocco il caricamento non finiva. Questo sintomo è stato segnalato prima della pubblicazione della 1.0.1: l’esito sul mio iPhone dopo l’aggiornamento non è ancora confermato. La Webview serve come confronto, non è la soluzione. Mantieni Android e Samsung Tizen. Non voglio un PC acceso, un Worker, un server esterno o un’altra estensione.

## Punto di partenza verificato

- Repository: [adam72881/mangayomi-anime-extensions](https://github.com/adam72881/mangayomi-anime-extensions), ramo `main`. [XChina 1.0.1 pubblicata](https://github.com/adam72881/mangayomi-anime-extensions/commit/685dde36a6405edeae6c67d7cb28b5ff34581020), ID `9284011657`. Controlla se nel frattempo ci sono modifiche locali o nuovi commit. Non sovrascriverli.
- Sorgente: `~/progetti/mangayomi-anime-extensions/src/xchina.js`
- Prove: `~/progetti/mangayomi-anime-extensions/test/xchina.mjs`
- Indice: `~/progetti/mangayomi-anime-extensions/anime_index.json` — [indirizzo pubblico letto da Mangayomi](https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/anime_index.json).
- Scrivi in italiano, inclusi commenti e messaggi di commit. Prima di modificare il codice, leggi l’indice e due o tre estensioni funzionanti dello stesso repository, per esempio AnimeWorld, LiveCamRips e Asian. Mantieni `mangayomiSources`, `DefaultExtension extends MProvider`, `new Client()` e `new Document(html)`. Non inventare URL, endpoint o selettori.

## Cosa funziona e non va perso

“Popolari” non è più limitato a 12 schede. Alterna le classifiche per visualizzazioni delle sezioni Produzioni cinesi, Film e Altri video. Le lunghezze sono ricavate dal sito: al controllo erano 671, 5 e 8 pagine, per un totale di 684. Non fissare questi numeri nel codice. La verifica ha riguardato otto pagine reali, 150 schede distinte e quattro immagini campione; l’intera sequenza è stata provata con dati simulati. Le 12 proposte della home sono rimaste in “In evidenza sul sito”. Conserva ricerca, recenti, filtri esistenti, miniature, `hasNextPage`, richieste sequenziali e pausa su 429. Non aggiungere altre fonti o filtri.

## Cosa ha già cambiato la 1.0.1

Nel sorgente esamina `waitFor` (riga 156), `hasAppHls` e `info` (351–357), `variantUrl` e `choosePlaylist` (413–427), `getVideoList` e `openVideo` (463–477). I numeri valgono per il commit indicato.

- La scheda non avvia lo stream. Al tocco il modulo mobile rilegge la master, seleziona la qualità più alta e conserva la query della variante. Mantiene la master quando occorre per le tracce separate. Non conservare riferimenti temporanei tra riproduzioni.
- Su mobile, se la versione dell’app espone `createHlsProxyUrl`, il modulo usa il servizio HLS integrato (“HLS app”), altrimenti passa il flusso pubblicato al lettore (“HLS diretto”). La disponibilità della funzione non dimostra che il servizio si avvii o che il video parta. Su Tizen la master va direttamente ad AVPlay.
- Il limite di 18 secondi riguarda le operazioni JavaScript dove sono disponibili i timer. Non può interrompere il buffering del lettore dopo che `getVideoList` ha restituito la sorgente.

## Evidenze e problema aperto

Su un campione: scheda, master e variante 720p hanno risposto HTTP 200. La variante conteneva 331 segmenti e `#EXT-X-KEY:METHOD=AES-128`. Una precedente lettura parziale del primo segmento ha dato 206: non è una prova di decodifica. Nella prova diretta controllata con PyAV su PC è arrivato HTTP 403 su una risorsa della playlist prima del primo segmento, con zero fotogrammi. L’unico tag con URI in quella posizione era `#EXT-X-KEY`. È un indizio, non una conferma della causa su iPhone. Non attribuire l’errore a Cloudflare, TLS, cookie o chiave senza prove. Il servizio HLS mobile è stato simulato nei test JS, non provato su dispositivo.

## Prossimi passi, in ordine

1. Verifica versione dell’estensione effettivamente installata, versione dell’app e modalità indicata nella scheda. Se non hai il telefono, chiedimi solo i dati che mancano. Non presumere che il mio iPhone usi AVPlayer o una specifica build di Mangayomi.
2. Isola il punto di arresto: ingresso e uscita di `getVideoList`, avvio dell’eventuale servizio integrato, apertura della sorgente da parte del player, primo fotogramma e avanzamento del tempo. Distingui un errore JS dal buffering successivo. Usa soltanto diagnostica anonima: fase, durata, stato HTTP e tipo di risorsa, mai URL firmati, cookie, token, chiavi o dati personali.
3. Confronta il comportamento con un flusso HLS di prova autorizzato nello stesso lettore. Controlla il contratto JS dell’app installata e la gestione nativa delle playlist. Usa solo i metodi supportati. Al primo rifiuto HTTP interrompi la prova: niente tentativi a raffica, aggiramenti dei blocchi o recupero manuale delle chiavi. Se serve una modifica dell’app o un’autorizzazione del servizio, spiega il limite prima di procedere oltre l’estensione.
4. Correggi la causa riproducibile con la modifica minima. Se il problema persiste, non presentare un timeout, una pagina Webview o una playlist HTTP 200 come video funzionante. Verifica sull’iPhone il primo fotogramma, almeno 30 secondi di riproduzione, audio se presente, salto avanti e riapertura. Distingui chiaramente prove fisiche, simulazioni e verifiche non eseguite.
5. Valida sintassi JS, JSON, test XChina e suite completa. Baseline confermata: 19 test XChina superati su 19; nel repository 75 su 76. L’errore già presente nel test Asian dipende da Sukebei Nyaa che riusa il vecchio ID Korz `9284011655`. Non cambiare ID, test o fonti estranee per nasconderlo.
6. Se apporti una correzione, aggiorna in modo coerente sorgente e indice alla successiva versione libera (1.0.2 se ancora disponibile), preserva l’ID XChina e controlla le differenze. Riporta cosa hai risolto e cosa resta da verificare. **Aspetta il mio nuovo OK prima di fare `git commit` e `git push`.** L’approvazione precedente riguardava solo la 1.0.1.

Riferimenti per la verifica: [Apple, playlist multivarianti e multimediali](https://developer.apple.com/documentation/http-live-streaming/multivariant-and-media-playlists) · [RFC 8216](https://www.rfc-editor.org/info/rfc8216/) · [esempio di servizio HLS in Mangayomi-F](https://github.com/mangayomi-forked/mangayomi-f/blob/b115f4a97b53dbe60ed93cd39743d241f29ce10d/packages/mangayomi-core/lib/services/http/hls_proxy.dart#L16-L58). Quest’ultimo è un riferimento, non la prova della versione installata.
*/
''',
    ),
  ),
  7719283641: (
    url: 'https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/src/iwara.js',
    official: {
      '1aedc56c77caca7205c87a74ef92df4bad41728aa5cd762fe5a8e2e959c911d5',
      'bcba7ce576af0354be442d7de7a56198921f63fa254e5bc188f09dd6573632dc',
      '681c33e7e5d99fb32e03a56aa923eb100f3afc06ccc9b0e9c176e8aa9550d12f',
    },
    preview: (
      version: '1.1.7',
      code: r'''const mangayomiSources = [
    {
        "name": "Iwara",
        "lang": "it",
        "baseUrl": "https://www.iwara.tv",
        "apiUrl": "https://api.iwara.tv",
        "iconUrl": "https://www.google.com/s2/favicons?sz=64&domain=iwara.tv",
        "typeSource": "single",
        "isNsfw": true,
        "itemType": 1,
        "version": "1.1.7",
        "dateFormat": "",
        "dateFormatLocale": "",
        "pkgPath": "anime/src/it/iwara.js",
    },
];

const API = "https://api.iwara.tv";
const FILES = "https://files.iwara.tv";
// Firma dei video: lo stesso «salt» del frontend di iwara (confermato anche da yt-dlp).
const SALT = "mSvL05GfEmeEmsEYfGCnVpEjYgTJraJN";
// Un semplice 403 non è un invito alla verifica del sito.
const UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
const PER = 32;

// Vista web nascosta dell'app (evaluateJavascriptViaWebview): apre l'indirizzo dei dati con il
// motore del browser vero, che può superare il controllo Cloudflare che il client HTTP
// dell'app non supera. Quando il controllo finisce la pagina si ricarica e mostra il JSON,
// che lo script legge e restituisce. Non serve fetch da www.iwara.tv: da qui quel sito
// risponde al controllo anche lui, e la richiesta incrociata fallirebbe.
const WEBVIEW_KEY = "iwara_webview_until";
const WEBVIEW_MEMORY_MS = 6 * 60 * 60 * 1000;
const WEBVIEW_TIME = 35; // secondi concessi alla vista web nascosta

// Script eseguito dentro la pagina dei dati: se il documento è già il JSON lo restituisce,
// altrimenti aspetta (il controllo Cloudflare ricarica la pagina e lo script riparte).
function iwaraWebScript(budgetMs) {
    return "(function () {\n" +
        "var budget = " + Number(budgetMs || 30000) + ";\n" +
        String.raw`    var done = false, started = Date.now();
    function send(o) { if (done) return; done = true; try { window.flutter_inappwebview.callHandler('setResponse', JSON.stringify(o)); } catch (e) {} }
    function text() {
        var t = '';
        try { t = document.body ? String(document.body.innerText || document.body.textContent || '') : ''; } catch (e) {}
        if (!t.trim()) { try { t = String(document.documentElement.textContent || ''); } catch (e) {} }
        return t.trim();
    }
    function pageChallenged() {
        var t = String(document.title || '');
        var h = '';
        try { h = document.documentElement ? String(document.documentElement.innerHTML || '').slice(0, 20000) : ''; } catch (e) {}
        return /Just a moment|Attention Required|Un attimo|Einen Moment/i.test(t) || /_cf_chl_opt|challenge-platform|cf-chl/i.test(h);
    }
    function step() {
        if (done) return;
        var t = text();
        if (/^[\[{]/.test(t)) {
            try { JSON.parse(t); send({ ok: true, status: 200, text: t }); return; } catch (e) {}
        }
        if (Date.now() - started < budget) { setTimeout(step, 500); return; }
        var ch = pageChallenged();
        send({ ok: false, challenge: ch, status: 0, why: ch ? 'attesa' : 'pagina senza dati' });
    }
    step();
})();` + "\n";
}

// SHA-1 (UTF-8 -> hex). Serve per l'header X-Version che sblocca le qualità alte.
function sha1(str) {
    function rotl(n, s) { return (n << s) | (n >>> (32 - s)); }
    function hx(n) { var s = "", v; for (var i = 7; i >= 0; i--) { v = (n >>> (i * 4)) & 0x0f; s += v.toString(16); } return s; }
    var b = [];
    for (var i = 0; i < str.length; i++) {
        var c = str.charCodeAt(i);
        if (c < 0x80) b.push(c);
        else if (c < 0x800) b.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
        else if (c < 0xd800 || c >= 0xe000) b.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
        else { i++; var c2 = str.charCodeAt(i); var cp = 0x10000 + (((c & 0x3ff) << 10) | (c2 & 0x3ff)); b.push(0xf0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3f), 0x80 | ((cp >> 6) & 0x3f), 0x80 | (cp & 0x3f)); }
    }
    var ml = b.length * 8;
    b.push(0x80);
    while (b.length % 64 !== 56) b.push(0);
    for (var i = 7; i >= 0; i--) b.push((ml / Math.pow(2, i * 8)) & 0xff);
    var h0 = 0x67452301, h1 = 0xEFCDAB89, h2 = 0x98BADCFE, h3 = 0x10325476, h4 = 0xC3D2E1F0;
    for (var j = 0; j < b.length; j += 64) {
        var w = new Array(80);
        for (var i = 0; i < 16; i++) w[i] = (b[j + i * 4] << 24) | (b[j + i * 4 + 1] << 16) | (b[j + i * 4 + 2] << 8) | (b[j + i * 4 + 3]);
        for (var i = 16; i < 80; i++) w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        var a = h0, bb = h1, c = h2, d = h3, e = h4;
        for (var i = 0; i < 80; i++) {
            var f, k;
            if (i < 20) { f = (bb & c) | (~bb & d); k = 0x5A827999; }
            else if (i < 40) { f = bb ^ c ^ d; k = 0x6ED9EBA1; }
            else if (i < 60) { f = (bb & c) | (bb & d) | (c & d); k = 0x8F1BBCDC; }
            else { f = bb ^ c ^ d; k = 0xCA62C1D6; }
            var t = (rotl(a, 5) + f + e + k + w[i]) | 0;
            e = d; d = c; c = rotl(bb, 30); bb = a; a = t;
        }
        h0 = (h0 + a) | 0; h1 = (h1 + bb) | 0; h2 = (h2 + c) | 0; h3 = (h3 + d) | 0; h4 = (h4 + e) | 0;
    }
    return hx(h0) + hx(h1) + hx(h2) + hx(h3) + hx(h4);
}

class DefaultExtension extends MProvider {
    hasApi(name, minBuild) {
        if (typeof mangayomi === "undefined" || !mangayomi ||
            typeof mangayomi.has !== "function" || !mangayomi.has(name)) return false;
        // Le build precedenti espongono gli stessi flag ma non tutte le correzioni.
        return !minBuild || (/^\d+$/.test(String(mangayomi.build)) && Number(mangayomi.build) >= minBuild);
    }

    constructor() {
        super();
        this.client = new Client();
    }

    hdr(extra) {
        var h = { "User-Agent": UA, "Accept": "application/json" };
        if (extra) for (var k in extra) h[k] = extra[k];
        return h;
    }

    // Il limite dell'app è per l'intera operazione (120 s). Evita di arrivarci ancora
    // in attesa di una delle ripetizioni automatiche del client HTTP, ma lascia
    // all'app il tempo di completare lo sblocco Cloudflare invisibile (dalla build 138).
    // La vista web nascosta c'è solo nelle app che espongono la funzione (non sulla TV).
    canWebView() {
        // Sulla 139 il controllo è già gestito dal client dell’app.
        if (this.hasApi("browserVerification", 139)) return false;
        if (typeof evaluateJavascriptViaWebview !== "function") return false;
        if (typeof Mly !== "undefined") return false;
        var os = (typeof mangayomi !== "undefined" && mangayomi && mangayomi.os) ? String(mangayomi.os).toLowerCase() : "";
        return os !== "tizen" && os !== "webos";
    }

    webviewRemembered() {
        try {
            var until = Number(new SharedPreferences().getString(WEBVIEW_KEY, "")) || 0;
            return until > Date.now();
        } catch (e) { return false; }
    }

    rememberWebview(on) {
        try { new SharedPreferences().setString(WEBVIEW_KEY, on ? String(Date.now() + WEBVIEW_MEMORY_MS) : ""); } catch (e) {}
    }

    // Apre l'indirizzo dei dati nella vista web nascosta e ne legge il JSON.
    // Risultato: { ok, status, body (JSON letto o null), challenge, why }.
    async viaWebView(url, extra) {
        var raw = "";
        try {
            // Nessun User-Agent: la vista web usa il suo, quello del browser vero.
            raw = await evaluateJavascriptViaWebview(url, extra || {}, [iwaraWebScript((WEBVIEW_TIME - 6) * 1000)], WEBVIEW_TIME);
        } catch (e) {
            return { ok: false, status: 0, body: null, challenge: false, why: "vista web non disponibile" };
        }
        var out = null;
        try { out = JSON.parse(String(raw || "null")); } catch (e) { out = null; }
        // Nessuna risposta non prova che il sito chieda una verifica.
        if (!out || typeof out !== "object") return { ok: false, status: 0, body: null, challenge: false, why: "nessuna risposta dalla vista web" };
        var body = null;
        if (typeof out.text === "string") { try { body = JSON.parse(out.text); } catch (e) { body = null; } }
        var status = Number(out.status) || 0;
        return { ok: !!out.ok && body !== null, status: status, body: body, challenge: !!out.challenge, why: String(out.why || "") };
    }

    webViewFailure(r) {
        if (r && r.challenge) return new Error("NEEDS_USER_VERIFICATION https://www.iwara.tv/");
        if (r && r.status === 429) return new Error("Iwara: troppe richieste (HTTP 429). Riprova più tardi.");
        if (r && r.status) return new Error("Iwara: anche dal browser dell'app la richiesta non è riuscita (HTTP " + r.status + ").");
        return new Error("Iwara: il browser dell'app non è riuscito a leggere i dati (" + ((r && r.why) || "nessuna risposta") + "). Riprova tra poco.");
    }

    async getJsonViaWebView(path) {
        var r = await this.viaWebView(API + path, null);
        if (r.ok && typeof r.body === "object" && !Array.isArray(r.body)) {
            this.rememberWebview(true);
            return r.body;
        }
        if (r.ok) r = { ok: false, status: r.status, challenge: false, why: "risposta non valida" };
        throw this.webViewFailure(r);
    }

    async getJson(path) {
        var useWeb = this.canWebView();
        var webTried = false;
        if (useWeb && this.webviewRemembered()) {
            webTried = true;
            try {
                return await this.getJsonViaWebView(path);
            } catch (e) {
                // La via dal browser non ha funzionato: si riprova quella normale.
                if (/NEEDS_USER_VERIFICATION/.test(String(e && e.message))) {
                    try {
                        return await this.getJsonDirect(path);
                    } catch (e2) {
                        if (e2 && e2.iwaraChallenge) throw e;
                        throw e2;
                    }
                }
            }
        }
        try {
            return await this.getJsonDirect(path);
        } catch (e) {
            if (useWeb && !webTried && e && e.iwaraChallenge) {
                try {
                    return await this.getJsonViaWebView(path);
                } catch (e2) {
                    if (/NEEDS_USER_VERIFICATION/.test(String(e2 && e2.message))) throw e2;
                    throw new Error(String(e.message) + " " + String(e2 && e2.message || ""));
                }
            }
            throw e;
        }
    }

    // Una pagina normale può citare la verifica negli script o nel titolo
    // di un contenuto. Esamina solo la risposta corrente e il titolo della pagina.
    browserCheck(response, status, reason) {
        if (status && status !== 200 && status !== 403 && status !== 503) return false;
        var raw = typeof response === "string" ? response : response && response.body;
        if (raw && (typeof raw === "object" || /^\s*[\[{]/.test(raw))) return false;
        var h = response && response.headers || {};
        for (var k of Object.keys(h)) {
            if (k.toLowerCase() === "cf-mitigated") return /(?:^|,)\s*challenge\s*(?:,|$)/i.test(String(h[k]));
        }
        // Dalla 145 il client conserva il segnale del server nella risposta.
        // Un titolo o un messaggio di errore non devono aprire il browser.
        if (this.hasApi("http", 145)) return false;
        if (/cloudflare (?:verification required|browser check)|verifica cloudflare richiesta/i.test(reason || "")) return true;
        if (typeof raw !== "string" || !/^\s*</.test(raw)) return false;
        // Compatibilità con i client precedenti che potevano omettere
        // l'intestazione o restituire un errore invece della risposta.
        var start = raw.slice(0, 32768);
        var head = start.split(/<body\b|<\/head\s*>/i)[0];
        var title = /<title\b[^>]*>\s*(?:Just a moment|Un attimo|Checking your browser)[.…\s]*<\/title\s*>/i;
        return title.test(head) && (status === 403 || status === 503 ||
            /_cf_chl_opt|cf-browser-verification|challenge-platform\//.test(start));
    }

    async getJsonDirect(path) {
        var timer, res, failure = "";
        try {
            var request = this.client.get(API + path, this.hdr(), 45000, { retry: false });
            if (typeof setTimeout === "function") {
                var deadline = new Promise(function (_, reject) {
                    timer = setTimeout(function () { reject(new Error("timeout")); }, 50000);
                });
                request = Promise.race([request, deadline]);
            }
            res = await request;
        } catch (e) {
            res = e && (e.response || e);
            failure = String(e && (e.message || e.code) || e || "");
        } finally {
            if (timer != null && typeof clearTimeout === "function") clearTimeout(timer);
        }
        var code = Number(res && (res.statusCode || res.status)) || 0;
        var status = /\b(?:HTTP(?:\/[\d.]+)?|status(?:\s*code)?)\s*[:=]?\s*([45]\d\d)\b/i.exec(failure);
        if (!code && status) code = Number(status[1]);
        if (code === 429) throw new Error("Iwara: troppe richieste (HTTP 429). Riprova più tardi.");
        var body = res && res.body;
        if (code === 200 && !failure) {
            var data = body;
            if (typeof data === "string") {
                try { data = JSON.parse(data.replace(/^\uFEFF/, "")); } catch (e) { data = null; }
            }
            if (data && typeof data === "object" && !Array.isArray(data)) return data;
        }
        if (this.browserCheck(res, code, failure)) {
            if (this.hasApi("browserVerification", 139) && this.hasApi("webview") &&
                typeof Mly === "undefined" && !/^(?:tizen|webos)$/i.test(mangayomi.os || "")) {
                throw new Error("NEEDS_USER_VERIFICATION https://www.iwara.tv/ Iwara: verifica Cloudflare richiesta.");
            }
            var ce = new Error("Iwara: verifica Cloudflare richiesta. Se appare la notifica dell’app, completa la verifica e riprova.");
            ce.iwaraChallenge = true;
            throw ce;
        }
        if (code === 403) throw new Error("Iwara: accesso negato (HTTP 403).");
        if (code && code !== 200) throw new Error("Iwara: richiesta non riuscita (HTTP " + code + ").");
        if (/timed?\s*out|ETIMEDOUT|-1001\b/i.test(failure)) throw new Error("Iwara: tempo di attesa scaduto. Riprova tra poco.");
        if (failure || !code) throw new Error("Iwara: connessione non riuscita. Controlla la rete e riprova.");
        throw new Error("Iwara: risposta non valida.");
    }

    // Copertina: miniatura personalizzata se c'è, altrimenti il frame scelto dal video.
    thumbOf(v) {
        var ct = v && v.customThumbnail;
        if (ct && ct.id && ct.name) return FILES + "/image/large/" + ct.id + "/" + ct.name;
        var f = v && v.file;
        if (f && f.id) {
            var n = typeof v.thumbnail === "number" ? v.thumbnail : 0;
            var nn = (n < 10 ? "0" : "") + n;
            return FILES + "/image/thumbnail/" + f.id + "/thumbnail-" + nn + ".jpg";
        }
        return "";
    }

    card(v) {
        return { name: String(v.title || v.slug || v.id), imageUrl: this.thumbOf(v), link: "/video/" + v.id };
    }

    mapList(data) {
        var self = this;
        if (!data || !Array.isArray(data.results)) throw new Error("Iwara: elenco non riconosciuto. Riprova più tardi.");
        return data.results
            .filter(function (v) { return v && v.id && !v.private && v.file && v.file.id; })
            .map(function (v) { return self.card(v); });
    }

    // /videos: count = (page+1)*limit+1 finché c'è una pagina dopo.
    // /search: count = totale vero. In entrambi i casi vale (page+1)*limit < count.
    hasNext(data, page0) {
        var total = (data && typeof data.count === "number") ? data.count : 0;
        return (page0 + 1) * PER < total;
    }

    // tags: id di una categoria/tag (opzionale). La virgola sarebbe un AND, qui
    // ne passiamo una sola. La ricerca per parola non accetta tags, solo lo sfoglio.
    async browse(sort, rating, tags, page) {
        var p = (page || 1) - 1;
        var url = "/videos?sort=" + encodeURIComponent(sort) + "&rating=" + encodeURIComponent(rating) + "&page=" + p + "&limit=" + PER;
        if (tags) url += "&tags=" + encodeURIComponent(tags);
        var data = await this.getJson(url);
        return { list: this.mapList(data), hasNextPage: this.hasNext(data, p) };
    }

    async getPopular(page, filters) {
        if (this.hasApi("filtersOnLists", 135) && filters && filters.length) {
            var sort = this.sortOf(filters);
            return this.browse(sort === "date" ? "trending" : sort, this.ratingOf(filters), this.categoryOf(filters), page);
        }
        return this.browse("trending", "all", "", page);
    }

    async getLatestUpdates(page, filters) {
        if (this.hasApi("filtersOnLists", 135) && filters && filters.length) {
            return this.browse(this.sortOf(filters), this.ratingOf(filters), this.categoryOf(filters), page);
        }
        return this.browse("date", "all", "", page);
    }

    async search(query, page, filters) {
        var q = String(query == null ? "" : query).trim();
        var p = (page || 1) - 1;
        if (!q) {
            return this.browse(this.sortOf(filters), this.ratingOf(filters), this.categoryOf(filters), page);
        }
        // La ricerca per parola vuole type=videos (plurale) e non accetta sort/rating.
        var data = await this.getJson("/search?type=videos&query=" + encodeURIComponent(q) + "&page=" + p + "&limit=" + PER);
        return { list: this.mapList(data), hasNextPage: this.hasNext(data, p) };
    }

    async getDetail(url) {
        var id = String(url).replace(/^\/video\//, "").split(/[?#]/)[0];
        var v = await this.getJson("/video/" + encodeURIComponent(id));
        if (v && /privateVideo/.test(String(v.message || ""))) throw new Error("Video privato: serve un account Iwara per vederlo.");
        if (v && /notFound/.test(String(v.message || ""))) throw new Error("Questo video non esiste più su Iwara.");
        var title = String(v.title || v.slug || id);
        var author = (v.user && (v.user.name || v.user.username)) || "";
        var genre = [];
        if (author) genre.push("@" + author);
        ((v.tags || [])).forEach(function (t) { if (t && t.id && genre.length < 8) genre.push(t.id); });
        var lines = [];
        if (typeof v.numViews === "number") lines.push(v.numViews + " visualizzazioni");
        if (v.rating === "ecchi") lines.push("+18");
        var body = String(v.body || "").trim();
        var description = (lines.join(" · ") + (body ? "\n\n" + body : "")).trim() || "Nessuna descrizione.";
        var chapter = { name: "Guarda", url: "/video/" + id, thumbnailUrl: this.thumbOf(v) };
        if (this.hasApi("stableEpisodeIds")) chapter.id = "iwara:" + id;
        if (this.hasApi("episodes") && v.file && Number(v.file.size) > 0) {
            chapter.downloadSize = (Number(v.file.size) / 1048576).toFixed(1) + " MiB";
        }
        var when = Date.parse(v.createdAt || "");
        if (when) chapter.dateUpload = String(when);
        return {
            name: title,
            link: "/video/" + id,
            imageUrl: this.thumbOf(v),
            author: author,
            description: description,
            genre: genre,
            status: 1,
            chapters: [chapter],
        };
    }

    async getVideoList(url) {
        var id = String(url).replace(/^\/video\//, "").split(/[?#]/)[0];
        var v = await this.getJson("/video/" + encodeURIComponent(id));
        if (v && /privateVideo/.test(String(v.message || ""))) throw new Error("Video privato: serve un account Iwara.");
        var fileUrl = v && v.fileUrl;
        if (!fileUrl) {
            if (v && v.embedUrl) throw new Error("Questo video è ospitato su un altro sito, non apribile qui.");
            throw new Error("Iwara: questo video non è riproducibile.");
        }
        var path = String(fileUrl).replace(/^https?:\/\/[^/]+/, "").split("?")[0];
        var lastSeg = path.split("/").filter(function (s) { return s; }).pop() || "";
        var expires = (String(fileUrl).match(/[?&]expires=([^&]+)/) || [])[1] || "";
        var xver = sha1(lastSeg + "_" + expires + "_" + SALT);
        var arr = null;
        var useWeb = this.canWebView();
        if (useWeb && this.webviewRemembered()) arr = await this.filesViaWebView(fileUrl, xver, false);
        if (!arr) {
            var fres = null;
            try { fres = await this.client.get(fileUrl, this.hdr({ "X-Version": xver })); } catch (e) { fres = e && e.response || null; }
            var status = Number(fres && (fres.statusCode || fres.status)) || 0;
            if (status === 429) throw new Error("Iwara: troppe richieste per i formati video (HTTP 429). Riprova più tardi.");
            if (status === 404 || status === 410) throw new Error("Iwara: video non disponibile (HTTP " + status + ").");
            if (fres && fres.statusCode === 200) {
                try { arr = JSON.parse(String(fres.body || "")); } catch (e) { arr = []; }
            } else if (useWeb) {
                arr = await this.filesViaWebView(fileUrl, xver, true);
            } else if (status >= 400) {
                throw new Error("Iwara: impossibile leggere i formati (HTTP " + status + ").");
            }
        }
        if (!Array.isArray(arr)) throw new Error("Iwara: impossibile ottenere i formati del video.");
        var rank = { "Source": 4, "540": 3, "360": 2, "preview": 0 };
        var out = [];
        (arr || []).forEach(function (f) {
            if (!f || f.name === "preview") return; // «preview» è una clip breve, non il video intero
            var src = (f.src && (f.src.view || f.src.download)) || "";
            if (!src) return;
            if (src.indexOf("//") === 0) src = "https:" + src;
            out.push({ url: src, originalUrl: src, quality: "Iwara · " + (f.name || "video"), headers: { "User-Agent": UA }, _r: rank[f.name] || 1 });
        });
        out.sort(function (a, b) { return b._r - a._r; });
        out.forEach(function (x) { delete x._r; });
        if (!out.length) throw new Error("Iwara: nessun formato disponibile per questo video.");
        return out;
    }

    // Formati del video dalla vista web nascosta, con lo stesso header X-Version.
    async filesViaWebView(fileUrl, xver, required) {
        var r = await this.viaWebView(fileUrl, { "X-Version": xver, "Accept": "application/json" });
        if (r.ok && Array.isArray(r.body)) return r.body;
        if (!required && !r.challenge) return null;
        if (r.challenge) throw this.webViewFailure(r);
        if (required) throw new Error("Iwara: impossibile ottenere i formati del video" + (r.status ? " (HTTP " + r.status + " dal browser dell'app)" : "") + ".");
        return null;
    }

    selectVal(filters, name, fallback) {
        try {
            for (var i = 0; i < (filters || []).length; i++) {
                var f = filters[i];
                if (f && f.type_name === "SelectFilter" && f.name === name && f.values && typeof f.state === "number") {
                    var v = f.values[f.state];
                    return (v && v.value) || fallback;
                }
            }
        } catch (e) {}
        return fallback;
    }

    sortOf(filters) {
        var v = this.selectVal(filters, "Ordine", "date");
        return (v === "trending" || v === "popularity" || v === "views" || v === "likes") ? v : "date";
    }

    ratingOf(filters) {
        var v = this.selectVal(filters, "Contenuti", "all");
        return (v === "ecchi" || v === "general") ? v : "all";
    }

    categoryOf(filters) {
        return this.selectVal(filters, "Categoria", "") || "";
    }

    getFilterList() {
        return [
            {
                type_name: "SelectFilter",
                name: "Ordine",
                state: 0,
                values: [
                    { type_name: "SelectOption", name: "Novità", value: "date" },
                    { type_name: "SelectOption", name: "Tendenza", value: "trending" },
                    { type_name: "SelectOption", name: "Popolari", value: "popularity" },
                    { type_name: "SelectOption", name: "Più visti", value: "views" },
                    { type_name: "SelectOption", name: "Più piaciuti", value: "likes" },
                ],
            },
            {
                type_name: "SelectFilter",
                name: "Contenuti",
                state: 0,
                values: [
                    { type_name: "SelectOption", name: "Tutti", value: "all" },
                    { type_name: "SelectOption", name: "Solo +18 (ecchi)", value: "ecchi" },
                    { type_name: "SelectOption", name: "Solo soft (general)", value: "general" },
                ],
            },
            {
                type_name: "SelectFilter",
                name: "Categoria",
                state: 0,
                values: [
                    { type_name: "SelectOption", name: "Tutte", value: "" },
                    { type_name: "SelectOption", name: "Cosplay", value: "cosplay" },
                    { type_name: "SelectOption", name: "MMD", value: "mikumikudance" },
                    { type_name: "SelectOption", name: "Koikatsu", value: "koikatsu" },
                    { type_name: "SelectOption", name: "Honey Select", value: "honey_select" },
                    { type_name: "SelectOption", name: "Virt-a-Mate", value: "virt_a_mate" },
                    { type_name: "SelectOption", name: "Blender", value: "blender" },
                    { type_name: "SelectOption", name: "SFM (Source Filmmaker)", value: "sfm" },
                    { type_name: "SelectOption", name: "AI generato", value: "ai_generated" },
                    { type_name: "SelectOption", name: "HMV", value: "hmv" },
                ],
            },
            { type_name: "HeaderFilter", name: "Senza testo vedi l'elenco secondo «Ordine», «Contenuti» e «Categoria». Con una parola cerchi (la ricerca ignora i filtri e mostra tutti i tipi)." },
        ];
    }

    getSourcePreferences() {
        return [];
    }
}
''',
    ),
  ),
  9284011658: (
    url: 'https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/src/socialmediagirls.js',
    official: {
      'ce85262aaee3bb0498c6e39fef3463bfb10e7b74a94959f2122199752a3fa962',
      '9c0fee7ba8991139a543745941dea93926bc4a41041bd3cf35a9d028dc82718b',
      '75c3d8f3ac26a37d8f6bd5caf7e2a87434195af9c25c1e1fe5d06c7f53af5cbf',
    },
    preview: (
      version: '1.0.4',
      code: r'''const mangayomiSources = [
    {
        "name": "SocialMediaGirls",
        "lang": "en",
        "baseUrl": "https://forums.socialmediagirls.com",
        "apiUrl": "",
        "iconUrl": "https://forums.socialmediagirls.com/data/assets/logo/favicon1.png",
        "typeSource": "single",
        "isNsfw": true,
        "itemType": 1,
        "version": "1.0.4",
        "dateFormat": "",
        "dateFormatLocale": "",
        "pkgPath": "anime/src/it/socialmediagirls.js",
    },
];

const FORUM = mangayomiSources[0].baseUrl;
const LOGO = mangayomiSources[0].iconUrl;
const UA =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
const LOGIN_HELP = "Per i contenuti riservati tocca «Accedi» nelle impostazioni di SocialMediaGirls.";
const LATEST = "/whats-new/posts/";
const TRENDING = "/trending-threads/";
const ORDER = "smg_forum_order";

// Sezioni della home del 30 dicembre. Anche la TV può aprire subito i filtri.
// Il menu viene aggiornato con le categorie realmente presenti sul forum.
const SECTION_MENU = [
    ["/categories/announcements.12/", "Annunci", [
        ["/forums/forum-guides-updates.13/", "Guide e aggiornamenti", "13"]
    ]],
    ["/categories/self-promotion.57/", "Autopromozione", [
        ["/forums/self-promotion.50/", "Autopromozione", "50"]
    ]],
    ["/categories/requests.86/", "Richieste", [
        ["/requests-suggestions/", "Richieste", "10"]
    ]],
    ["/categories/social-media.85/", "Social media", [
        ["/youtubers/", "Youtubers", "2"],
        ["/twitch-streamers/", "Dirette Twitch", "3"],
        ["/forums/kick.147/", "Kick", "147"],
        ["/instagram-models/", "Modelli Instagram", "4"],
        ["/forums/video-sharing-streaming-apps.78/", "App video e dirette", "78"],
        ["/forums/more-social-media-sites.153/", "Altri social", "153"]
    ]],
    ["/categories/premium-sites.83/", "Siti premium", [
        ["/forums/onlyfans.138/", "Onlyfans", "138"]
    ]],
    ["/categories/more-categories.141/", "Altre categorie", [
        ["/forums/celebrities.20/", "Celebrità", "20"],
        ["/forums/foot-fetish.73/", "Feticismo dei piedi", "73"],
        ["/memberme/", "MemberMe", "31"],
        ["/forums/transgender-non-binary.76/", "Transgender / non binario", "76"],
        ["/forums/online-marketplaces.90/", "Mercati online", "90"],
        ["/adult-comics-animations/", "Fumetti e animazioni per adulti", "120"],
        ["/forums/deviantart.154/", "DeviantArt", "154"],
        ["/forums/camwhores-tv.156/", "CamWhores.tv", "156"],
        ["/forums/megathreads.155/", "Megathreads", "155"],
        ["/forums/male-gay.157/", "Uomini / Gay", "157"]
    ]],
    ["/categories/worldwide.131/", "Paesi e lingue", [
        ["/forums/brazilian-portuguese.135/", "Brasiliano e portoghese", "135"],
        ["/forums/french.132/", "Francese", "132"],
        ["/forums/hungarian.134/", "Ungherese", "134"],
        ["/forums/spanish.133/", "Spagnolo", "133"],
        ["/forums/balkan.164/", "Balcani", "164"],
        ["/forums/other-countries-regions.168/", "Altri paesi e regioni", "168"]
    ]],
    ["/categories/discussion.9/", "Discussioni", [
        ["/off-topic/", "Fuori tema", "11"],
        ["/forums/model-reviews.159/", "Recensioni", "159"],
        ["/forums/premium-link-downloads.33/", "Download premium", "33"]
    ]]
];
const SECTION_VERSION = "smg-sezioni-v2";
const NO_RESULTS = () => ({ list: [], hasNextPage: false });

function sectionPath(path) {
    return /^\/(?:forums\/)?[a-z0-9][a-z0-9.-]*\/$/i.test(path) &&
        !/^\/(?:login|logout|account|register|search|admin|captcha|members|threads|posts)\//i.test(path);
}

function sectionNames(menu) {
    return new Map(menu.flatMap(group => group[2].map(item => [item[0], item])));
}


// Le richieste dell'estensione rimangono sul forum. Un link nel testo di un
// messaggio non è un indirizzo da caricare con la sessione dell'utente.
function localPath(value) {
    let path = String(value || "").trim();
    if (path.startsWith(FORUM + "/")) path = path.slice(FORUM.length);
    if (!/^\/(?!\/)/.test(path) || /[\\\s\x00-\x1f]|(?:^|\/)(?:\.|%2e){1,2}(?:[/?#]|$)/i.test(path)) return "";
    return path.split("#")[0];
}

function threadPath(value) {
    const match = /^\/threads\/((?:[^/?#]+\.)?[1-9]\d*)(?:[/?]|$)/.exec(localPath(value));
    return match ? "/threads/" + match[1] + "/" : "";
}

function threadId(path) {
    const match = /([0-9]+)\/$/.exec(threadPath(path));
    return match ? match[1] : "";
}

function pageNumber(value) {
    if (value == null) return 1;
    if (!/^[1-9]\d{0,6}$/.test(String(value))) throw new Error("Numero di pagina non valido.");
    return Number(value);
}

function header(response, name) {
    const headers = response && response.headers || {};
    const key = Object.keys(headers).find(item => item.toLowerCase() === name);
    return key ? String(headers[key]) : "";
}

function element(root, selector) {
    // Il ponte mobile può restituire un elemento vuoto invece di null.
    const found = root && root.selectFirst(selector);
    return found && found.localName ? found : null;
}

function label(node) {
    return node ? String(node.text || "").replace(/\s+/g, " ").trim() : "";
}

function imageCandidates(node) {
    const candidates = String(node.attr("srcset") || "").split(",").map(part => {
        const bits = part.trim().split(/\s+/);
        return { url: bits[0], size: parseFloat(bits[1]) || 1 };
    }).sort((a, b) => b.size - a.size);
    candidates.push({ url: node.attr("src") });
    return candidates;
}

function portrait(node) {
    if (!node) return "";
    for (const item of imageCandidates(node)) {
        const path = localPath(item.url);
        if (/^\/data\/avatars\/[a-z0-9\/_-]+\.(?:jpe?g|png|webp)(?:\?\d+)?$/i.test(path)) return FORUM + path;
    }
    return "";
}

function forumImage(raw) {
    const url = publicLink(String(raw || "").replace(/^\/\//, "https://").replace(/&amp;/g, "&"));
    if (!/^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}\/[^\s\\]+$/i.test(url)) return "";
    if (/^https:\/\/(?:[^/]+\.)?(?:local|localhost|internal|home|lan)\//i.test(url)) return "";
    return /\.(?:jpe?g|png|gif|avif|webp)(?:[?#]|$)/i.test(url) ? url : "";
}

function thumbnail(node) {
    if (!node || /\bsmilie\b/.test(node.className || "")) return "";
    for (const item of imageCandidates(node)) {
        const value = forumImage(item.url);
        if (value) return value;
    }
    return "";
}

function publicLink(value) {
    const raw = String(value || "").trim().replace(/^\/\//, "https://");
    const path = localPath(raw);
    const url = path ? FORUM + path : raw;
    if (!/^https:\/\/[a-z0-9.-]+(?:\/[^\s\\]*)?$/i.test(url)) return "";
    if (/[?&](?:_xfToken|tfa|access_token|auth_token)=/i.test(url)) return "";
    if (/^\/(?:login|register|logout|account)(?:[/?]|$)/i.test(path)) return "";
    return url;
}

function inlineVideo(value) {
    const path = localPath(value);
    return /^\/(?:attachments|data|media)\/[^?#]+\.(?:mp4|webm|m4v)$/i.test(path) ? FORUM + path : "";
}

function photo(value) {
    const path = localPath(value);
    return /^\/(?:attachments|data|media|proxy)\/[^?#]+\.(?:png|webp|jpe?g|gif)$/i.test(path) ? FORUM + path : "";
}

function forumDate(ms) {
    if (!ms) return "";
    const date = new Date(Number(ms));
    const months = ["gen", "feb", "mar", "apr", "mag", "giu", "lug", "ago", "set", "ott", "nov", "dic"];
    return date.getDate() + " " + months[date.getMonth()] + " " + date.getFullYear();
}

// Il motore dell'app raggruppa i risultati per selettore, non per posizione
// nel documento. Ripristina l'ordine prima di scartare i nodi annidati.
function orderedBlocks(body, selector, markup) {
    // Un messaggio di solo testo non richiede una selezione del DOM.
    if (!markup.includes("<")) return [];
    const offsets = new Map();
    const matches = [];
    for (const node of body.select(selector)) {
        const html = node.outerHtml;
        const at = html ? markup.indexOf(html, offsets.get(html) || 0) : -1;
        if (at < 0) continue;
        const end = at + html.length;
        offsets.set(html, end);
        matches.push({ at, end, node });
    }
    matches.sort((a, b) => a.at - b.at || b.end - a.end);
    return matches;
}

function shortTitle(url, title) {
    const host = url.split("/")[2];
    const name = String(title || "").trim();
    if (name && !/^https?:\/\//i.test(name) && !/^login\b/i.test(name)) return name.slice(0, 76);
    if (threadPath(url)) return threadPath(url).split("/")[2].replace(/\.\d+$/, "").replace(/-/g, " ").slice(0, 76);
    return (host + url.split(/[?#]/)[0].slice(8 + host.length)).slice(0, 72);
}

function episodeState(id, cursor) {
    if (!cursor) return { id, rev: 2, last: 1, ranges: [], guest: false };
    const invalid = new Error("Punto di ripresa della discussione non valido.");
    let state;
    try {
        state = JSON.parse(cursor);
    } catch (_) {
        throw invalid;
    }
    if (!state || state.id !== id || !Number.isInteger(state.last) || state.last < 1 ||
        state.last > 9999999 || !Array.isArray(state.ranges)) throw invalid;
    let previous = 0;
    for (const range of state.ranges) {
        if (!Array.isArray(range) || range.length !== 2 || !range.every(Number.isInteger) ||
            range[0] <= previous || range[0] > range[1] || range[1] > state.last) throw invalid;
        previous = range[1];
    }
    // La 1.0.0 segnava come complete anche le pagine con soli lettori esterni.
    // Riesaminarle una volta senza eliminare cronologia o URL già memorizzati.
    return { id, rev: 2, last: state.last, ranges: state.rev === 2 ? state.ranges : [], guest: state.guest === true };
}

function rememberPage(state, number) {
    const ranges = state.ranges.concat([[number, number]]).sort((a, b) => a[0] - b[0]);
    state.ranges = [];
    for (const range of ranges) {
        const previous = state.ranges[state.ranges.length - 1];
        if (previous && range[0] <= previous[1] + 1) previous[1] = Math.max(previous[1], range[1]);
        else state.ranges.push(range);
    }
}

function missingPage(state, oldest) {
    const ranges = state.ranges;
    if (!ranges.length) return oldest ? 1 : state.last;
    const first = ranges[0];
    const last = ranges[ranges.length - 1];
    if (oldest) return first[0] > 1 ? 1 : first[1] === state.last ? 0 : first[1] + 1;
    return last[1] < state.last ? state.last : last[0] - 1;
}

class DefaultExtension extends MProvider {
    constructor() {
        super();
        this.client = new Client({ followRedirects: false, verifyCertificates: true });
        this.pending = new Map();
        this.menu = null;
        this._sizes = {};
        this._posters = {};
        this._attachments = {};
        this._previews = new Map();
    }

    get supportsLatest() {
        return true;
    }

    hasApi(feature) {
        return typeof mangayomi !== "undefined" && mangayomi && typeof mangayomi.has === "function" &&
            mangayomi.has(feature) && !(typeof Mly !== "undefined" && Mly && Mly.runtime);
    }

    getHeaders() {
        return { Referer: FORUM + "/" };
    }

    savedMenu() {
        if (this.menu) return this.menu;
        const raw = this.cache && this.cache.get(SECTION_VERSION);
        if (raw) {
            try {
                const menu = JSON.parse(raw);
                if (Array.isArray(menu) && menu.length) this.menu = menu;
            } catch (_) {}
        }
        return this.menu || SECTION_MENU;
    }

    rememberMenu(root) {
        const groups = [];
        const byUrl = sectionNames(SECTION_MENU);
        for (const category of root.select(".block--category")) {
            const heading = element(category, ".block-header a");
            const path = localPath(heading && heading.attr("href"));
            if (!/^\/categories\/[a-z0-9.-]+\/$/i.test(path)) continue;
            const entries = [];
            for (const node of category.select(".node--forum")) {
                const a = element(node, ".node-title a");
                const link = localPath(a && a.attr("href"));
                const id = /\bnode--id(\d+)\b/.exec(node.className || "");
                if (!sectionPath(link) || !label(a) || !id) continue;
                const known = byUrl.get(link);
                entries.push([link, known ? known[1] : label(a), id[1]]);
            }
            const known = SECTION_MENU.find(group => group[0] === path);
            if (entries.length) groups.push([path, known ? known[1] : label(heading), entries]);
        }
        if (!groups.length) return;
        this.menu = groups;
        if (this.cache) this.cache.set(SECTION_VERSION, JSON.stringify(groups), 10 * 60000);
    }

    getFilterList(context) {
        // I filtri non devono aspettare una richiesta HTTP. La home aggiorna
        // le sezioni alla lettura e le selezioni sono associate al valore.
        return this.filters(context && context.filters);
    }

    value(filters, name) {
        const item = Array.isArray(filters) && filters.find(f => f && f.name === name);
        if (!item) return "";
        const selected = item.values && item.values[Number(item.state)];
        return selected && selected.value != null ? String(selected.value) : "";
    }

    filters(previous) {
        const groups = this.savedMenu();
        const select = (name, options) => {
            const saved = this.value(previous, name);
            const state = Math.max(0, options.findIndex(row => row[0] === saved));
            return { type_name: "SelectFilter", name, state,
                values: options.map(row => ({ type_name: "SelectOption", name: row[1], value: row[0] })) };
        };
        const category = this.value(previous, "Categoria");
        const options = [["", "Tutte le sezioni"]];
        for (const group of groups) {
            if (category && category !== group[0]) continue;
            for (const entry of group[2]) options.push([entry[0], entry[1]]);
        }
        return [
            select("Navigazione", [["", "Automatica"], ["home", "Home"], ["trending", "In tendenza"], ["latest", "Nuovi messaggi"]]),
            select("Categoria", [["", "Tutto il forum"]].concat(groups.map(group => [group[0], group[1]]))),
            select("Sezione", options),
            select("Ordine sezione", [["", "Come sul sito"], ["last_post_date", "Ultimo messaggio"],
                ["post_date", "Data di apertura"], ["reply_count", "Più risposte"], ["view_count", "Più visualizzate"], ["title", "Titolo A–Z"]]),
            select("Periodo sezione", [["", "Come sul sito"], ["7", "Ultima settimana"], ["14", "Ultime due settimane"],
                ["30", "Ultimi 30 giorni"], ["60", "Ultimi 60 giorni"], ["90", "Ultimi 90 giorni"], ["182", "Ultimi 6 mesi"], ["365", "Ultimo anno"]]),
            select("Cerca in", [["", "Titoli e messaggi"], ["title", "Solo titoli"]]),
            select("Ordine ricerca", [["", "Come sul sito"], ["date", "Più recenti"], ["relevance", "Pertinenza"]]),
        ];
    }

    selection(filters) {
        const groups = this.savedMenu();
        const group = groups.find(g => g[0] === this.value(filters, "Categoria"));
        const section = this.value(filters, "Sezione");
        const item = section && sectionNames(group ? [group] : groups).get(section);
        return { group, item, nav: this.value(filters, "Navigazione"),
            order: this.value(filters, "Ordine sezione"), days: this.value(filters, "Periodo sezione") };
    }

    sectionTarget(path) {
        for (const base of sectionNames(this.savedMenu()).keys()) {
            if (!sectionPath(base) || !path.startsWith(base)) continue;
            if (/^(?:filters|page-[1-9][0-9]{0,6})?(?:\?[^#\s]*)?$/.test(path.slice(base.length))) return base;
        }
        return "";
    }

    getSourcePreferences() {
        return [{
            key: ORDER,
            listPreference: {
                title: "Ordine di video e discussioni",
                summary: "La stessa scelta vale per i messaggi e per i video della discussione.",
                entries: ["Più recenti prima", "Più vecchi prima"],
                entryValues: ["newest", "oldest"],
                valueIndex: 0,
            },
        }];
    }

    oldestFirst() {
        try {
            const value = new SharedPreferences().get(ORDER);
            return value === "oldest" || String(value) === "1";
        } catch (_) {
            return false;
        }
    }

    get cache() {
        return this.hasApi("cache") && mangayomi.cache || null;
    }

    get progressive() {
        return this.hasApi("episodesAutoContinue") && this.hasApi("partialEpisodes") &&
            this.hasApi("episodeResume") && typeof mangayomi.episodeResume === "function";
    }

    supportsLogin() {
        return this.hasApi("login") && this.hasApi("webview");
    }

    getLoginFields() {
        // Nessun campo nativo per le credenziali, neanche sulle build 138–140.
        return [];
    }

    verification(path) {
        if (!this.supportsLogin()) return new Error("Completa l’accesso sul sito del forum e riprova.");
        return new Error("NEEDS_USER_VERIFICATION " + FORUM + path + " Completa il controllo sul forum e chiudi la pagina.");
    }

    async login() {
        // Chiamato solo da Accedi e una volta al ritorno dalla pagina ufficiale.
        // Il browser e Client condividono già la sessione: niente copie di cookie,
        // invio di password o controllo periodico in background.
        const home = await this.page("/", null, true);
        if (!home.signedIn || home.template !== "forum_list") throw this.verification("/login/");
        return { browserSession: true };
    }

    async logout() {
        this.pending.clear();
        if (this.cache) this.cache.clear();
    }

    async page(path, form, signingIn) {
        if (!form && this.pending.has(path)) return this.pending.get(path);
        const task = this.request(path, form, signingIn);
        if (form) return task;
        this.pending.set(path, task);
        try {
            return await task;
        } finally {
            this.pending.delete(path);
        }
    }

    async request(path, form, signingIn) {
        const cache = this.cache;
        const wait = "Il forum ha limitato le richieste. Riprova più tardi.";
        if (cache && cache.get("pause")) throw new Error(wait);
        const access = () => signingIn ? this.verification("/login/") : new Error(LOGIN_HELP);
        for (let hop = 0; hop <= 2; hop++) {
            const local = localPath(path);
            const section = this.sectionTarget(local);
            if (!local || (!section && !/^\/(?:$|threads\/|whats-new\/posts\/|trending-threads\/|search\/)/.test(local))) {
                throw new Error("Destinazione non valida per SocialMediaGirls.");
            }
            const headers = { Accept: "text/html,application/xhtml+xml", Referer: FORUM + "/" };
            let response;
            try {
                if (form && hop === 0 && (/^\/search\/[a-z0-9_-]*\/?$/i.test(local) || (section && local === section + "filters"))) {
                    headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8";
                    headers.Origin = FORUM;
                    headers.Referer = FORUM + (section || "/search/");
                    response = await this.client.post(FORUM + local, headers, form, 15000, { retry: false });
                } else {
                    response = await this.client.get(FORUM + local, headers, 15000, { retry: false });
                }
            } catch (error) {
                if (/NEEDS_USER_VERIFICATION/.test(String(error))) throw this.verification(signingIn ? "/login/" : "/");
                if (Number(error && (error.statusCode || error.status)) !== 429) {
                    throw new Error("Connessione a SocialMediaGirls non riuscita. Riprova.");
                }
                response = error.response || error;
            }
            const status = Number(response.statusCode || response.status);
            if (status === 429) {
                const retry = header(response, "retry-after");
                const ms = /^\d+$/.test(retry) ? Number(retry) * 1000 : Date.parse(retry) - Date.now();
                if (cache) cache.set("pause", "1", ms > 0 ? ms : 60000);
                throw new Error(wait);
            }
            if (status >= 300 && status < 400) {
                const target = localPath(header(response, "location"));
                if (/^\/login(?:[/?]|$)/.test(target)) throw access();
                if (/^\/captcha(?:[/?]|$)/.test(target)) throw this.verification("/captcha/");
                if (!target || target === local || hop === 2) throw new Error("Il forum non ha restituito una pagina valida.");
                path = target;
                continue;
            }
            if (!status || status >= 500) throw new Error("SocialMediaGirls non è disponibile. Riprova più tardi.");
            if (status === 404) throw new Error("La pagina non esiste più su SocialMediaGirls.");
            if (status === 401) throw access();
            const root = new Document(String(response.body || "")).documentElement;
            const template = root.attr("data-template");
            const state = root.attr("data-logged-in");
            if (template === "captcha") throw this.verification("/captcha/");
            if (template === "login" || template === "login_two_step") throw access();
            if (status === 403) throw new Error("Il forum non consente di aprire questa pagina.");
            if (status >= 400 || template === "error") throw new Error("Il forum non ha accettato la richiesta.");
            if (!template || (state !== "true" && state !== "false") || (signingIn && template !== "forum_list")) {
                throw new Error("Pagina del forum non riconosciuta. Riprova più tardi.");
            }
            // Il selettore di Mangayomi richiede un elemento con un genitore.
            // Leggi i metadati su <html>, poi cerca dentro <body> senza riparsare la pagina.
            const body = root.children.find(child => child.localName === "body");
            if (!body) throw new Error("Pagina incompleta di SocialMediaGirls.");
            body.template = template;
            body.signedIn = state === "true";
            body.contentKey = root.attr("data-content-key");
            return body;
        }
    }

    rememberCover(link, value) {
        if (value && this.cache && !/[?#]/.test(value)) this.cache.set("cover:" + threadId(link), value, 300000);
        return value;
    }

    knownCover(url) {
        return this.cache && this.cache.get("cover:" + threadId(url)) || "";
    }

    async getCover(url) {
        // Non scaricare una discussione per ogni tessera.
        return this.knownCover(url) || null;
    }

    getImageHeaders(url) {
        return localPath(url) ? this.getHeaders() : {};
    }

    cards(root, home) {
        const list = [];
        const seen = new Set();
        const rows = home ? ".node--forum" : ".structItem--thread, .contentRow";
        const titles = home ? "a.node-extra-title" : '.structItem-title a[href*="/threads/"], .contentRow-title a[href*="/threads/"]';
        for (const row of root.select(rows)) {
            const title = element(row, titles);
            const link = threadPath(title && title.attr("href"));
            const id = threadId(link);
            if (!id || seen.has(id)) continue;
            const name = (home && title.attr("title")) || label(title);
            if (!name) continue;
            seen.add(id);
            const section = home && label(element(row, ".node-title a"));
            const avatar = element(row, ".structItem-iconContainer img, .node-extra-icon img, .contentRow-figure img");
            const dtt = element(row, "a.dtt-thread-thumbnail img");
            const cover = thumbnail(dtt) || this.knownCover(link);
            if (cover) this.rememberCover(link, cover);
            list.push({ name: section ? section + " · " + name : name, link, imageUrl: cover || portrait(avatar) });
        }
        return list;
    }

    nextPage(root, prefix) {
        const next = element(root, "a.pageNav-jump--next");
        const path = localPath(next && next.attr("href"));
        return path.startsWith(prefix) ? path : "";
    }

    async getPopular(page, filters) {
        return this.browse(pageNumber(page), filters, "trending");
    }

    async getLatestUpdates(page, filters) {
        return this.browse(pageNumber(page), filters, "latest");
    }

    async browse(n, filters, defaultNav) {
        const selection = this.selection(filters);
        if (selection.item) return this.sectionList(selection, n);
        if (selection.group) return n === 1 ? this.home(selection.group[0]) : NO_RESULTS();
        if (selection.order || selection.days) throw new Error("Per ordinare o limitare il periodo scegli una sezione.");
        const nav = selection.nav || defaultNav;
        if (nav === "home") return n === 1 ? this.home() : NO_RESULTS();
        if (nav === "latest") return this.latest(n);
        const root = await this.page(TRENDING + (n === 1 ? "" : "?prefix_id=0&page=" + n));
        const list = this.cards(root, false);
        // Le tendenze riservate mostrano agli ospiti soltanto un annuncio.
        if (n === 1 && list.length <= 1 && !root.signedIn) return this.home();
        return { list, hasNextPage: !!list.length && !!this.nextPage(root, TRENDING) };
    }

    async home(category) {
        const root = await this.page("/");
        this.rememberMenu(root);
        let target = root;
        if (category) {
            target = Array.from(root.select(".block--category")).find(group => {
                const a = element(group, ".block-header a");
                return a && localPath(a.attr("href")) === category;
            });
            if (!target) throw new Error("Categoria non più presente. Riapri i filtri.");
        }
        return { list: this.cards(target, true), hasNextPage: false };
    }

    async sectionList(selection, n) {
        const base = selection.item[0];
        const key = "nav:" + base + "|" + selection.order + "|" + selection.days + "|";
        let path = n > 1 && this.cache && this.cache.get(key + n);
        let root;
        if (path && this.sectionTarget(path) === base) {
            root = await this.page(path);
        } else {
            root = await this.page(base);
            if (selection.order || selection.days) {
                const menu = Array.from(root.select("div.menu--wide")).find(m => localPath(m.attr("data-href")) === base + "filters");
                if (!menu) throw new Error("Il forum non consente di ordinare questa sezione.");
                const action = localPath(menu.attr("data-href"));
                const page = await this.page(action);
                const form = Array.from(page.select("form")).find(f => localPath(f.attr("action")) === action &&
                    String(f.attr("method")).toLowerCase() === "post");
                if (!form) throw new Error("Il forum non ha mostrato i filtri della sezione.");
                const params = [];
                for (const input of form.select("input")) {
                    const name = input.attr("name");
                    if (input.attr("type") === "hidden" && (name === "_xfToken" || name === "apply")) {
                        params.push(name + "=" + encodeURIComponent(input.attr("value") || ""));
                    }
                }
                const options = {order: selection.order, last_days: selection.days,
                    direction: selection.order === "title" ? "asc" : "desc"};
                for (const name of Object.keys(options)) {
                    const value = options[name];
                    if (!value) continue;
                    const select = element(form, 'select[name="' + name + '"]');
                    if (!select || !Array.from(select.select("option")).some(o => o.attr("value") === value)) {
                        throw new Error("Questa sezione non offre il filtro scelto.");
                    }
                    params.push(name + "=" + encodeURIComponent(value));
                }
                root = await this.page(action, params.join("&"));
            }
            if (n > 1) {
                path = this.nextPage(root, base);
                if (!path || !/\/page-2(?:\?|$)/.test(path)) return NO_RESULTS();
                root = await this.page(path.replace(/\/page-2(?=\?|$)/, "/page-" + n));
            }
        }
        const list = this.cards(root, false);
        const next = this.nextPage(root, base);
        const more = !!list.length && !!next && this.sectionTarget(next) === base &&
            next.split("?")[0] === base + "page-" + (n + 1);
        if (more && this.cache) this.cache.set(key + (n + 1), next, 180000);
        return {list, hasNextPage: more};
    }

    async latest(page) {
        const n = pageNumber(page);
        const cache = this.cache;
        let first = n > 1 && cache && cache.get("latest");
        let root;
        if (!first || !/^\/whats-new\/posts\/\d+\/$/.test(first)) {
            root = await this.page(LATEST);
            const match = /^(\/whats-new\/posts\/\d+\/)page-2$/.exec(this.nextPage(root, LATEST));
            first = match && match[1];
            if (cache && first) cache.set("latest", first, 120000);
        }
        if (n > 1) {
            if (!first) return { list: [], hasNextPage: false };
            root = await this.page(first + "page-" + n);
        }
        const list = this.cards(root, false);
        return { list, hasNextPage: !!list.length && !!this.nextPage(root, LATEST) };
    }

    async search(query, page, filters) {
        const q = String(query || "").trim();
        const n = pageNumber(page);
        const empty = { list: [], hasNextPage: false };
        if (!q) return this.browse(n, filters, "home");
        const link = threadPath(q);
        if (link) {
            if (n !== 1) return empty;
            const name = link.split("/")[2].replace(/\.\d+$/, "").replace(/-/g, " ");
            return { list: [{ name, link, imageUrl: LOGO }], hasNextPage: false };
        }
        if (/^(?:\w+:|\/)/.test(q)) throw new Error("Incolla il link di una discussione di SocialMediaGirls.");
        const pageForm = await this.page("/search/");
        if (!pageForm.signedIn) throw new Error(LOGIN_HELP);
        // Usa esclusivamente il modulo di ricerca restituito dal forum.
        // Non riprodurre campi di accesso né inviare il modulo su altri domini.
        let results = null;
        for (const form of pageForm.select("form")) {
            const target = localPath(form.attr("action"));
            if (!/^\/search\/[a-z0-9_-]*\/?$/i.test(target) || String(form.attr("method")).toLowerCase() !== "post") continue;
            const fields = Array.from(form.select("input"));
            if (!fields.some(field => field.attr("name") === "keywords")) continue;
            if (fields.some(field => field.attr("type") === "password")) continue;
            const body = ["keywords=" + encodeURIComponent(q)];
            for (const field of fields) {
                const key = field.attr("name");
                if (field.attr("type") !== "hidden" || (key !== "_xfToken" && key !== "search_type")) continue;
                body.push(encodeURIComponent(key) + "=" + encodeURIComponent(field.attr("value") || ""));
            }
            if (this.value(filters, "Cerca in") === "title") {
                const field = fields.find(f => f.attr("name") === "c[title_only]");
                if (!field) throw new Error("Il forum non offre la ricerca per titolo in questo modulo.");
                body.push("c%5Btitle_only%5D=" + encodeURIComponent(field.attr("value") || "1"));
            }
            const order = this.value(filters, "Ordine ricerca");
            if (order) {
                const choices = Array.from(form.select('select[name="order"] option, input[name="order"]'));
                if (!choices.some(o => o.attr("value") === order)) throw new Error("Ordine di ricerca non disponibile sul forum.");
                body.push("order=" + encodeURIComponent(order));
            }
            const where = this.selection(filters);
            if (where.item || where.group) {
                const allowed = Array.from(form.select('select option')).map(o => o.attr("value"));
                const select = Array.from(form.select("select")).find(s => s.attr("name") === "c[nodes][]");
                const ids = (where.item ? [where.item] : where.group[2]).map(item => item[2]);
                if (!select || !ids.every(value => allowed.includes(value))) throw new Error("Ricerca nella sezione non disponibile su questa pagina.");
                for (const id of ids) body.push("c%5Bnodes%5D%5B%5D=" + encodeURIComponent(id));
            }
            results = await this.page(target, body.join("&"));
            break;
        }
        if (!results) throw new Error("Il forum non ha mostrato un modulo di ricerca utilizzabile.");
        if (n > 1) {
            const next = this.nextPage(results, "/search/");
            if (!/^\/search\/\d+\//.test(next)) return empty;
            const path = next.replace(/(\/page-|[?&]page=)2(?=\?|&|$)/, (_, prefix) => prefix + n);
            if (path === next && n !== 2) return empty;
            results = await this.page(path);
        }
        const list = this.cards(results, false);
        return { list, hasNextPage: !!list.length && !!this.nextPage(results, "/search/") };
    }

    async thread(url, number) {
        const link = threadPath(url);
        if (!link) throw new Error("Indirizzo della discussione non valido.");
        const root = await this.page(link + (number === 1 ? "" : "page-" + number));
        if (root.template !== "thread_view") throw new Error("Discussione non disponibile.");
        const current = Number(label(element(root, ".pageNav-page--current")));
        if ((current && current !== number) || (root.contentKey && root.contentKey !== "thread-" + threadId(link))) {
            throw new Error("Il forum ha restituito una pagina diversa. Aggiorna la discussione.");
        }
        const posts = [];
        const seen = new Set();
        const episodes = new Map();
        const count = { videos: 0 };
        for (const article of root.select("article.message--post")) {
            const id = /^(?:js-)?post-([1-9]\d*)$/.exec(article.attr("id") || article.attr("data-content"));
            const body = element(article, "article.message-body .bbWrapper");
            if (!id || seen.has(id[1]) || !body) continue;
            seen.add(id[1]);
            const time = element(article, "time.u-dt");
            const stamp = time && time.attr("data-timestamp");
            const dateUpload = /^\d{9,10}$/.test(stamp) ? String(Number(stamp) * 1000) : "";
            const blocks = this.blocks(body, episodes, dateUpload, number, count);
            if (!blocks.length) {
                // Non perdere la posizione dei messaggi che contengono solo un elemento non supportato.
                blocks.push({ type: "text", text: "Questo messaggio non contiene elementi leggibili nell’app." });
            }
            posts.push({
                id: id[1], author: article.attr("data-author") || label(element(article, ".message-name .username")),
                avatar: portrait(element(article, ".message-avatar img")), date: forumDate(dateUpload), dateUpload,
                url: FORUM + "/posts/" + id[1] + "/", blocks,
                text: blocks.filter(b => b.type === "text").map(b => b.text).join("\n"),
            });
        }
        let last = number;
        for (const a of root.select("a.pageNavSimple-el--last, li.pageNav-page a, a.pageNav-jump--next")) {
            const path = localPath(a.attr("href"));
            const match = /\/page-([1-9]\d{0,6})(?:\?|$)/.exec(path);
            if (match && threadId(path) === threadId(link)) last = Math.max(last, Number(match[1]));
        }
        return {
            link, number, last, posts, signedIn: root.signedIn,
            name: label(element(root, "h1.p-title-value")) || "SocialMediaGirls",
            episodes: Array.from(episodes.values()),
        };
    }

    // Usa solo i blocchi mostrati dal forum. Nessuna richiesta per link,
    // contenuti nascosti, citazioni, lettori incorporati o allegati esterni.
    blocks(body, episodes, dateUpload, page, count) {
        // Una sola numerazione per pagina. Una cartella o un duplicato non
        // devono incrementarla né richiedere di scorrere di nuovo l'elenco.
        if (!count) {
            count = { videos: 0 };
            for (const row of episodes.values()) if (row.kind === "video") count.videos++;
        }
        const hidden = 'script, style, template, [hidden], [aria-hidden="true"], .is-hidden, .u-hidden, ' +
            ".bbCodeBlock--hide, .bbCodeBlock--hidden, .bbCodeSpoiler, .bbCodeInlineSpoiler, .bbCodeBlock--spoiler";
        const restricted = ".hlfg-hidden-content, .hlfg-login-link";
        const elements = hidden + ", " + restricted + ", .bbCodeBlock--quote, .bbCodeBlock--unfurl, a, video, audio, iframe, img";
        const blocks = [];
        const markup = body.innerHtml;
        const native = this.hasApi("forumMedia");
        const seenMedia = new Map();
        const provider = this;
        let end = 0;
        let hint = false;
        let inline = "";
        function flush() {
            const fragment = inline;
            inline = "";
            const html = fragment.replace(/<br\b[^>]*>|<\/(?:p|div|li|h[1-6])>/gi, "\n").replace(/<[^>]*>/g, "");
            const raw = html.includes("&") ? new Document("<div>" + html + "</div>").body.text : html;
            const value = raw.replace(/Click here to load [\w.-]+ media\.?/gi, "")
                .replace(/[ \t\u00a0]+/g, " ").replace(/ *\n */g, "\n").replace(/\n{3,}/g, "\n\n").trim();
            if (!value) return;
            // Alcuni messaggi mostrano direttamente dominio e percorso,
            // senza tag o schema. Accetta solo lettori che già conosciamo.
            const links = /(^|[\s(\[：]|:(?!\/))(((?:https:)?\/\/)?[a-z0-9.-]+\.[a-z]{2,}\/[^\s<>"']+)/gi;
            let found, start = 0;
            while ((found = links.exec(value))) {
                const shown = found[2].replace(/[.,;:!)\]]+$/, "");
                const raw = publicLink(found[3] ? shown : "https://" + shown);
                if (!raw) continue;
                const player = provider.player(raw);
                if (!found[3] && (!player || player.direct)) continue;
                const photoLink = native && provider.hasApi("forumPreviews") && provider.goonboxId(raw);
                if (!photoLink && (!player || (player.album && !isCollection(player)) || provider.attachmentLabel(player, raw))) continue;
                const text = value.slice(start, found.index + found[1].length).trim();
                if (text) blocks.push({ type: "text", text });
                if (photoLink) add({ type: "photo", url: raw, title: "Apri foto" });
                else if (isCollection(player)) collection(player, "", "");
                else video(player.url, player.name, "", player.key);
                start = found.index + found[1].length + shown.length;
            }
            const text = value.slice(start).trim();
            if (text) blocks.push({ type: "text", text });
        }
        function add(block) {
            flush();
            blocks.push(block);
        }
        function collection(player, label, preview) {
            const link = player.url;
            const bunkr = player.name === "Bunkr" && player.album;
            const type = bunkr ? "Album Bunkr" : player.name === "Pixeldrain" ? "Apri Pixeldrain" : "Cartella Gofile";
            const caption = String(label || "").trim();
            const visible = caption && !/[<>]|https?:|gofile|bunkr|pixeldrain|\.\.\.|…/i.test(caption);
            const title = type + " · " + (visible ? caption.slice(0, 60) : link.split("/").pop());
            // Solo la 141 instrada le cartelle dei due servizi verso Gofile.
            // Sulle altre versioni non presentare l'album come un video.
            if (!native || !provider.hasApi("forumFolders")) {
                add({ type: "link", title, url: link, thumbnailUrl: preview });
                return;
            }
            const id = "folder:" + player.key;
            const row = episodes.get(id) || { id, name: title, url: link, kind: "folder", dateUpload };
            if (preview && !row.thumbnailUrl) row.thumbnailUrl = preview;
            episodes.set(id, row);
            const existing = seenMedia.get(id);
            if (existing) {
                if (!existing.thumbnailUrl && preview) existing.thumbnailUrl = preview;
                return;
            }
            const block = { type: "folder", episodeId: id, url: row.url, title: row.name, thumbnailUrl: row.thumbnailUrl };
            seenMedia.set(id, block);
            add(block);
        }
        function isCollection(player) {
            return player && (player.folder || (player.name === "Bunkr" && player.album));
        }
        function video(url, title, preview, key = url) {
            let episode = episodes.get(key);
            if (!episode) {
                const position = ++count.videos;
                const name = "Video " + position + " · Pagina " + page + " · " + (title || "SocialMediaGirls");
                // I mirror dello stesso file condividono una riga. Conserva
                // l'URL del primo lettore come id per la cronologia già salvata.
                episode = { id: url, name, url, dateUpload, kind: "video" };
                episodes.set(key, episode);
            }
            if (preview && !episode.thumbnailUrl) episode.thumbnailUrl = preview;
            const existing = seenMedia.get(key);
            if (existing) {
                if (!existing.thumbnailUrl && preview) existing.thumbnailUrl = preview;
                return;
            }
            const block = {
                type: "video", episodeId: episode.id, title: episode.name,
                url: episode.url, thumbnailUrl: episode.thumbnailUrl,
            };
            seenMedia.set(key, block);
            add(block);
        }
        function mediaHref(value) {
            const url = publicLink(value);
            if (url) return url;
            // Senza protocollo accetta solo un percorso completo di un
            // lettore noto, mai una destinazione ricavata dal testo del link.
            const shown = String(value || "").trim();
            if (!/^[a-z0-9.-]+\.[a-z]{2,}\/[^\s?#]+$/i.test(shown)) return "";
            const candidate = publicLink("https://" + shown);
            const item = candidate && provider.player(candidate);
            return item && !item.direct ? candidate : "";
        }
        function cardAnchor(node) {
            const first = element(node, "a[href]");
            if (!first) return null;
            // Una scheda può mostrare prima il logo (home), poi il file.
            // Non sostituire conferme, pagine del forum o domini diversi.
            const home = publicLink(first.attr("href")).replace(/\/$/, "");
            if (!/^https:\/\/[a-z0-9.-]+$/i.test(home) || home === FORUM) return first;
            for (const anchor of node.select("a[href]")) {
                const url = mediaHref(anchor.attr("href"));
                if (!url.startsWith(home + "/")) continue;
                const player = provider.player(url);
                if (player) return anchor;
            }
            return first;
        }
        for (const item of orderedBlocks(body, elements, markup)) {
            if (item.at < end) continue;
            inline += markup.slice(end, item.at);
            end = item.end;
            const node = item.node;
            const classes = node.className.split(/\s+/);
            if (node.hasAttr("hidden") || node.attr("aria-hidden") === "true" ||
                classes.some(c => /^(?:is-hidden|u-hidden|bbCode(?:Inline)?Spoiler|bbCodeBlock--(?:hidden|hide|spoiler))$/.test(c))) continue;
            if (classes.includes("hlfg-hidden-content") || classes.includes("hlfg-login-link") ||
                /^\/login(?:[/?]|$)/.test(localPath(node.attr("href")))) {
                if (!hint) add({ type: "text", text: LOGIN_HELP });
                hint = true;
                continue;
            }
            if (node.localName !== "img" && element(node, hidden + ", " + restricted)) continue;
            // Le faccine di XenForo sono immagini nel testo, non foto o copertine.
            if (node.localName === "img" && classes.includes("smilie")) {
                inline += String(node.attr("alt") || "").replace(/&/g, "&amp;").replace(/</g, "&lt;");
                continue;
            }
            if (classes.includes("bbCodeBlock--quote")) {
                const quote = label(element(node, ".bbCodeBlock-expandContent") || node).replace(/Click to expand(?:\.{3}|…)\s*$/i, "").trim();
                if (quote) add({ type: "quote", text: quote, author: node.attr("data-quote") || "" });
            } else if (node.localName === "video" || node.localName === "iframe") {
                const source = element(node, "source");
                const target = publicLink(node.attr("src") || (source && source.attr("src")));
                const inlineFile = inlineVideo(target);
                const player = this.player(target);
                const poster = forumImage(node.attr("poster"));
                if (inlineFile) video(inlineFile, node.attr("title"), poster);
                else if (isCollection(player)) collection(player, node.attr("title"), poster);
                else if (player && !player.album) video(player.url, player.name, poster, player.key);
                else if (target) add({ type: "link", url: target, title: shortTitle(target, node.attr("title")) });
            } else {
                const unfurl = classes.includes("bbCodeBlock--unfurl");
                const anchor = unfurl ? cardAnchor(node) : node;
                if (!anchor || !["a", "img"].includes(anchor.localName)) continue;
                const asImage = anchor.localName === "img";
                const url = asImage ? thumbnail(anchor) || publicLink(anchor.attr("src")) : mediaHref(anchor.attr("href"));
                if (!url) continue;
                const image = asImage ? anchor : element(node, "img");
                const text = label(anchor);
                // Alcuni post contengono un tag immagine scritto come testo.
                // Leggi solo l'indirizzo: non eseguire né mostrare il markup.
                const escaped = /^<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["']/i.exec(text);
                const preview = thumbnail(image) || forumImage(escaped && escaped[1]);
                const player = this.player(url);
                const direct = inlineVideo(url);
                if (isCollection(player)) {
                    collection(player, text, preview);
                } else if (/^\/goto\/link-confir/i.test(localPath(url))) {
                    // Nessuna richiesta indiretta: l'avviso del forum richiede
                    // un gesto dell'utente e non è di per sé un URL video.
                    const host = /\bgofile\.io\b/i.test(text) ? "Gofile"
                        : /\bbunkr\.[a-z]+\b/i.test(text) ? "Bunkr" : "Collegamento";
                    add({ type: "link", url, title: host + " · Apri la conferma sul forum" });
                } else if (direct) {
                    video(direct, "SocialMediaGirls", preview);
                } else if (player && !player.folder && !player.album) {
                    const notVideo = this.attachmentLabel(player, player.url) || this.attachmentLabel(player, text);
                    if (notVideo) add({ type: "link", url: player.url, title: notVideo });
                    else video(player.url, player.name, preview, player.key);
                } else if (player && player.album) {
                    add({ type: "link", title: "Album " + player.name, url: player.url, thumbnailUrl: preview });
                } else if ((preview || this.goonboxId(url)) && native && this.hasApi("forumPreviews")) {
                    add({ type: "photo", url, thumbnailUrl: preview, title: "Apri foto" });
                } else if (preview && !localPath(preview) && this.hasApi("forumPreviews")) {
                    // Sulla 140 il blocco immagine è disponibile anche senza forumMedia.
                    add({ type: "image", url: preview });
                } else {
                    const title = escaped ? "Apri immagine"
                        : shortTitle(url, text.replace(/<[^>]*>/g, "").trim());
                    const inSentence = !unfurl && !player && !image &&
                        /[^\s<>]/.test(inline.split(/<br\b[^>]*>|<\/p>/i).pop().replace(/<[^>]*>/g, "")) &&
                        /^\s*[^<\s]/.test(markup.slice(end));
                    if (inSentence) inline += title.replace(/&/g, "&amp;").replace(/</g, "&lt;");
                    else add({ type: "link", url, title });
                }
            }
        }
        inline += markup.slice(end);
        flush();
        return blocks;
    }

    // La cache resta in memoria, è separata per sorgente e viene svuotata
    // dall'app all'accesso. I post pubblici si riusano una volta sola.
    handOff(result) {
        const cache = this.cache;
        if (!cache) return;
        const id = threadId(result.link);
        cache.set("last:" + id, String(result.last), 15000);
        const key = "posts:" + id + ":" + result.number;
        cache.remove(key);
        if (result.signedIn) return;
        const data = JSON.stringify({ number: result.number, last: result.last, posts: result.posts });
        if (data.length < 100000) cache.set(key, data, 15000);
    }

    async discussionPage(link, number) {
        const key = "posts:" + threadId(link) + ":" + number;
        const value = this.cache && this.cache.get(key);
        if (value) {
            this.cache.remove(key);
            return JSON.parse(value);
        }
        const result = await this.thread(link, number);
        // Solo riferimenti stabili ai lettori. Niente testo privato, cookie,
        // parametri temporanei o indirizzi di riproduzione nella coda.
        if (this.cache && this.progressive && result.episodes.length) {
            const rows = result.episodes.map(row => {
                const copy = Object.assign({}, row);
                if (/[?#]/.test(copy.thumbnailUrl || "")) delete copy.thumbnailUrl;
                return copy;
            });
            const key = "visited:" + threadId(link);
            const data = JSON.stringify({ number, last: result.last, guest: !result.signedIn, episodes: rows });
            if (data.length < 80000 && rows.every(row => !/[?#]/.test(row.url))) {
                this.cache.set(key + ":" + number, data, 60000);
                const previous = (this.cache.get(key) || "").split(",").filter(n => n && n !== String(number));
                this.cache.set(key, [number].concat(previous.slice(0, 7)).join(","), 60000);
            }
        }
        return result;
    }

    visitedPage(state) {
        if (!this.cache) return null;
        const key = "visited:" + state.id;
        const numbers = (this.cache.get(key) || "").split(",").filter(Boolean);
        while (numbers.length) {
            const number = Number(numbers.shift());
            if (!Number.isInteger(number) || number < 1 || number > state.last ||
                state.ranges.some(range => number >= range[0] && number <= range[1])) continue;
            const rowKey = key + ":" + number;
            const saved = this.cache.get(rowKey);
            if (!saved) continue;
            this.cache.remove(rowKey);
            this.cache.set(key, numbers.join(","), 60000);
            const result = JSON.parse(saved);
            if (result.number === number && result.guest === state.guest) return result;
        }
        this.cache.remove(key);
        return null;
    }

    async getForumPosts(url, page, cursor) {
        if (!this.hasApi("forumPosts")) return null;
        const link = threadPath(url);
        if (!link) throw new Error("Indirizzo della discussione non valido.");
        const requested = pageNumber(page);
        const modern = this.hasApi("forumCursor");
        const newest = !this.oldestFirst();
        let current = requested;
        let last = 0;
        let result;
        if (cursor) {
            // La 138 incrementa sempre il numero richiesto, anche all'indietro.
            const legacy = !modern && /^smg:(\d{1,7}):(\d{1,7}):(\d{1,7})$/.exec(String(cursor));
            if (legacy) {
                if (Number(legacy[1]) === requested) {
                    current = pageNumber(legacy[2]);
                    last = pageNumber(legacy[3]);
                    if (current > last) throw new Error("Pagina della discussione non valida.");
                }
            } else if (cursor !== "goto") {
                const target = pageNumber(cursor);
                if (modern) current = target;
            }
        } else if (newest && requested === 1) {
            const known = this.cache && this.cache.get("last:" + threadId(link));
            if (known) last = pageNumber(known);
            else {
                result = await this.discussionPage(link, 1);
                last = result.last;
            }
            current = last;
        }
        let next;
        for (let attempt = 0; attempt < 3; attempt++) {
            if (!result || result.number !== current) result = await this.discussionPage(link, current);
            last = Math.max(last, result.last);
            next = newest ? current - 1 : current + 1;
            if (next > last || next < 1) next = 0;
            // Dalla 139 i salti sulle pagine vuote sono già gestiti dall'app.
            if (modern || !next || result.posts.length || attempt === 2) break;
            current = next;
        }
        const continuation = !next ? null : modern ? String(next) : "smg:" + (requested + 1) + ":" + next + ":" + last;
        return {
            posts: newest ? result.posts.slice().reverse() : result.posts,
            page: modern ? current : requested, totalPages: last, hasNextPage: !!next, cursor: continuation,
        };
    }

    threadCover(result, pages) {
        const saved = this.knownCover(result.link);
        if (saved) return saved;
        // Usa solo anteprime già presenti nei messaggi accessibili, senza
        // aprire un lettore o una pagina ulteriore per cercare l'immagine.
        for (const page of pages) {
            const video = page.episodes.find(row => row.kind === "video" && row.thumbnailUrl);
            if (video) return this.rememberCover(result.link, video.thumbnailUrl);
        }
        for (const page of pages) {
            for (const post of page.posts) {
                for (const block of post.blocks) {
                    const image = block.thumbnailUrl || (block.type === "image" && block.url);
                    if (image) return this.rememberCover(result.link, image);
                }
            }
        }
        return "";
    }

    detailInfo(result, pages = [result]) {
        const first = result.posts[0];
        const hasDiscussion = !!this.hasApi("forumPosts");
        const limited = !result.signedIn && pages.some(page => page.posts.some(post =>
            post.blocks.some(block => block.type === "text" && block.text === LOGIN_HELP)));
        let description = hasDiscussion ? "Apri Discussione per leggere i messaggi." : (first && first.text || "");
        if (limited) description = LOGIN_HELP;
        return {
            name: result.name, link: result.link, imageUrl: this.threadCover(result, pages),
            author: result.number === 1 && first ? first.author : "",
            description, hasDiscussion,
        };
    }

    // Solo per i video, indipendente dal cursore di lettura dei messaggi.
    // L'app conserva gli intervalli letti: un'ora fuori libreria, senza
    // scadenza in libreria. Il cursore non contiene URL, cookie o testi.
    async episodeBatch(link, opening, cursor) {
        const oldestFirst = this.oldestFirst();
        const state = episodeState(threadId(link), cursor);
        const target = opening ? state.last : missingPage(state, oldestFirst);
        const pages = [];
        const visited = opening ? null : this.visitedPage(state);
        let accessRequired = false;
        if (visited) {
            pages.push(visited);
        } else if (target) {
            const first = await this.thread(link, target);
            const guest = !first.signedIn;
            if (state.guest !== guest) {
                // Non considerare già lette dopo l'accesso le pagine viste da
                // ospite. Una sessione scaduta non fa avanzare il cursore.
                if (!opening) {
                    if (guest) throw new Error(LOGIN_HELP);
                    throw new Error("Accesso cambiato. Aggiorna la discussione.");
                }
                state.guest = guest;
                state.ranges = [];
            }
            state.last = Math.max(state.last, first.last);
            pages.push(first);
            if (opening && target < state.last) {
                // Anche da ospite la pagina iniziale non è necessariamente
                // quella più recente. Mai più di due letture all'apertura.
                try {
                    const latest = await this.thread(link, state.last);
                    if (latest.signedIn !== first.signedIn) throw new Error(LOGIN_HELP);
                    pages.push(latest);
                } catch (error) {
                    if (!guest || error.message !== LOGIN_HELP) throw error;
                    // La prima pagina resta leggibile. Indicare il limite di
                    // accesso invece di fingere che l'elenco sia completo.
                    accessRequired = true;
                }
            }
        }
        const unique = new Map();
        for (const result of pages) {
            rememberPage(state, result.number);
            if (!visited) this.handOff(result);
            for (const item of result.episodes) unique.set(item.id, item);
        }
        const episodes = Array.from(unique.values());
        if (!oldestFirst) episodes.reverse();
        const pagesDone = state.ranges.reduce((done, range) => done + range[1] - range[0] + 1, 0);
        const more = pagesDone < state.last;
        const batch = {
            episodes, pagesDone, pagesTotal: state.last, hasNextPage: more && !accessRequired, partial: more,
            // Da ospite le altre pagine si caricano con lo scorrimento, non in massa.
            autoContinue: !state.guest, oldestFirst,
            nextDelayMs: visited ? 800 : pagesDone >= 40 ? 5500 : pagesDone >= 12 ? 3000 : episodes.length ? 1650 : 1200,
            cursor: JSON.stringify(state),
        };
        if (opening && (cursor || !state.guest || accessRequired)) batch.resumeCursor = batch.cursor;
        const info = opening ? this.detailInfo(pages[0], pages.slice().reverse()) : null;
        if (accessRequired) info.description = LOGIN_HELP;
        return { info, batch };
    }

    async getDetail(url) {
        const link = threadPath(url);
        if (!link) throw new Error("Indirizzo della discussione non valido.");
        if (!this.progressive) {
            const result = await this.thread(link, 1);
            this.handOff(result);
            const episodes = this.oldestFirst() ? result.episodes : result.episodes.slice().reverse();
            return Object.assign(this.detailInfo(result), { episodes });
        }
        const key = "refresh:" + threadId(link);
        if (this.cache) this.cache.remove(key);
        const resume = mangayomi.episodeResume(url);
        const result = await this.episodeBatch(link, true, resume);
        result.info.episodePage = result.batch;
        // La 142 può chiedere nuovamente la stessa pagina durante Aggiorna.
        if (resume && this.cache && !result.batch.episodes.some(row => /[?#]/.test(row.url + (row.thumbnailUrl || "")))) {
            const data = JSON.stringify(result.batch);
            if (data.length < 100000) this.cache.set(key, data, 3500);
        }
        return result.info;
    }

    async getEpisodes(url, page, cursor) {
        if (!this.progressive) return null;
        const link = threadPath(url);
        if (!link) throw new Error("Indirizzo della discussione non valido.");
        const opening = pageNumber(page) === 1;
        if (!opening && !cursor) throw new Error("Aggiorna la discussione per riprendere il caricamento.");
        const key = "refresh:" + threadId(link);
        const pending = opening && !cursor && this.cache && this.cache.get(key);
        if (pending) {
            this.cache.remove(key);
            return JSON.parse(pending);
        }
        const result = await this.episodeBatch(link, opening, cursor);
        return result.batch;
    }

    // Stessi lettori di SimpCity, chiamati solo dalla miniatura visibile o al tocco.
    // Nessun invio di dati del forum agli host dei filmati.
    goonboxId(value) {
        var match = /^https:\/\/(?:www\.)?goonbox\.cr\/img\/([a-z0-9_-]{1,128})\/?(?:[?#][^\s]*)?$/i.exec(value || "");
        return match ? match[1] : "";
    }

    async photoPreview(id) {
        var res = await this.client.get("https://goonbox.cr/api/images/" + id,
            { "Accept": "application/json", "User-Agent": UA });
        if (!res || res.statusCode !== 200) return "";
        var data = JSON.parse(String(res.body || "null"));
        if (!data || data.is_deleted || !data.image) return "";
        for (var value of [data.image.medium_url, data.image.thumb_url, data.image.original_url]) {
            var src = String(value || "").trim().replace(/&amp;/g, "&");
            if (src.indexOf("//") === 0) src = "https:" + src;
            else if (src.charAt(0) === "/") src = "https://goonbox.cr" + src;
            if (forumImage(src)) return src;
        }
        return "";
    }

    async getThumbnail(url) {
        const photoId = this.hasApi("forumMedia") && this.goonboxId(url);
        if (photoId) return (await this.photoPreview(photoId)) || null;
        const player = this.player(url);
        if (!player || player.direct || player.folder || player.album || this.attachmentLabel(player, url)) return null;
        if (this._posters[player.url]) return this._posters[player.url];
        if (this._previews.has(player.key)) return this._previews.get(player.key);
        const task = this.previewInfo(player).then(info => {
            if (info.attachment) this._attachments[player.key] = info.attachment;
            if (info.thumb) this.rememberImage(this._posters, player.url, info.thumb);
            return info.thumb || null;
        });
        this._previews.set(player.key, task);
        try { return await task; }
        finally { this._previews.delete(player.key); }
    }

    attachmentLabel(player, value) {
        if (!player || player.name !== "Filester" || player.album) return "";
        var name = String(value || "").trim().replace(/\s*\|\s*filester(?:\.[a-z]+)?\s*$/i, "");
        var ext = name.match(/\.(zip|rar|7z|tar|gz|bz2|xz|pdf|png|jpe?g|webp|gif|avif|mp3|flac|wav|txt|exe|apk|iso)(?:[?#].*)?$/i);
        if (!ext) return "";
        return (/^(?:zip|rar|7z|tar|gz|bz2|xz)$/i.test(ext[1]) ? "Archivio " : "File ") + ext[1].toUpperCase() + " · Filester";
    }

    // Un file visibile nel messaggio non è un iframe da interrogare. Non
    // aprire servizi di conferma, link di login o indirizzi locali come video.
    directClip(value) {
        const url = String(value || "").trim().replace(/&amp;/g, "&");
        const file = /^https:\/\/((?:[a-z\d-]+\.)+[a-z]{2,})\/(?:[^\s\\?#]*\/)?[^\s\\/?#]+\.(mp4|webm|m4v|m3u8)$/i.exec(url);
        if (!file || url.length > 2048 || /[<>"\x00-\x20]|%(?:2f|5c|0d|0a)|\/(?:\.|%2e){1,2}\//i.test(url)) return null;
        const host = file[1].toLowerCase();
        if (/(?:^|\.)(?:localhost|local|internal|home|lan|arpa|onion)$/.test(host)) return null;
        if (/(?:^|\.)(?:simpcity\.cr|socialmediagirls\.com)$/.test(host)) return null;
        // I link ai lettori restano di competenza del relativo servizio.
        if (/(?:^|\.)(?:bunkr|filester|gofile|turbo|cyberdrop|pixeldrain)\.[a-z]+$/.test(host)) return null;
        const kind = file[2].toLowerCase();
        const name = kind === "m3u8" ? "HLS" : kind.toUpperCase();
        return { url, key: "file:" + url, name, direct: true };
    }

    async directStreams(clip) {
        // Le richieste di riproduzione esterne non ereditano l'account del forum.
        const headers = { "User-Agent": UA };
        const stream = (url, quality) => ({ url, originalUrl: clip.url, quality, headers });
        if (clip.name !== "HLS") return [stream(clip.url, clip.name + " · Originale")];
        const response = await this.client.get(clip.url, headers);
        if (!response || response.statusCode !== 200) {
            const status = response && response.statusCode;
            throw new Error("Playlist HLS non disponibile" + (status ? " (HTTP " + status + ")" : "") + ".");
        }
        const body = String(response.body || "").trim();
        if (!/^#EXTM3U(?:\s|$)/.test(body)) throw new Error("Il collegamento non restituisce una playlist HLS.");
        // Non separare le tracce audio o i sottotitoli dalla playlist originale.
        if (/^#EXT-X-MEDIA:/m.test(body)) return [stream(clip.url, "HLS · Automatica")];
        if (!/^#EXT-X-STREAM-INF:/m.test(body)) {
            if (/^#EXTINF:/m.test(body)) return [stream(clip.url, "HLS · Originale")];
            throw new Error("La playlist HLS non contiene filmati.");
        }
        const variants = new Map();
        const lines = body.split(/\r?\n/).map(row => row.trim());
        const origin = clip.url.split("/").slice(0, 3).join("/");
        const directory = clip.url.slice(0, clip.url.lastIndexOf("/") + 1);
        for (let n = 0; n + 1 < lines.length; n++) {
            if (!lines[n].startsWith("#EXT-X-STREAM-INF:")) continue;
            const height = Number((/\bRESOLUTION=\d+x(\d+)/i.exec(lines[n]) || [])[1]) || 0;
            const rate = Number((/[:,]BANDWIDTH=(\d+)/i.exec(lines[n]) || [])[1]) || 0;
            const raw = lines[n + 1];
            if (!raw || raw.startsWith("#") || raw.startsWith("//")) continue;
            const url = /^https:\/\//i.test(raw) ? raw : raw[0] === "/" ? origin + raw : directory + raw;
            const item = this.directClip(url);
            if (!item || item.name !== "HLS") continue;
            variants.set(url, { url, height, rate });
        }
        // Se il server usa URL relativi complessi, il lettore HLS nativo
        // gestisce direttamente la master senza riscrivere gli indirizzi.
        if (!variants.size) return [stream(clip.url, "HLS · Automatica")];
        return Array.from(variants.values()).sort((a, b) => b.height - a.height || b.rate - a.rate)
            .map(row => stream(row.url, row.height ? row.height + "p" : "HLS"));
    }

    player(value) {
        var url = String(value || "").trim().replace(/&amp;/g, "&");
        if (url.indexOf(FORUM + "https://") === 0) url = url.slice(FORUM.length);
        if (url.indexOf(FORUM + "/https://") === 0) url = url.slice(FORUM.length + 1);
        var link = url.split("#")[0].split("?")[0].replace(/\/+$/, "");
        var path = link.match(/^https:\/\/([a-z0-9.]+)\/([a-z]+)\/([\w.%-]+)$/i);
        if (!path || /^(?:\.|%2e){1,2}$/i.test(path[3]) || /%2f|%5c/i.test(path[3])) return this.directClip(url);
        var host = path[1].toLowerCase(), kind = path[2], id = path[3];
        var name, album = false;
        if (/^bunkr\.(?:by|si|fi|cr|pk|ws|site|sx|black|ac|ci|ps|ph|ru)$/.test(host) && /^[afv]$/.test(kind)) {
            name = "Bunkr";
            album = kind === "a";
            if (album && !/^[\w-]{1,128}$/.test(id)) return null;
            // Come in GoFile, l'identificativo resta identico tra i domini di Bunkr.
            // Conserva anche il nome completo nei vecchi collegamenti /v/nome-codice.mp4.
            kind = album ? "a" : "f";
        } else if (/^filester\.(?:gg|me|sh|si)$/.test(host) && /^[df]$/.test(kind)) {
            name = "Filester";
            album = kind === "f";
        } else if ((host === "gofile.io" || host === "www.gofile.io") && kind === "d" && /^[a-z0-9][\w-]{0,127}$/i.test(id)) {
            name = "Gofile";
            host = "gofile.io";
        } else if (host === "pixeldrain.com" && /^[ul]$/.test(kind) && /^[a-z0-9]{1,128}$/i.test(id) &&
                   this.hasApi("forumMedia") && this.hasApi("forumFolders")) {
            name = "Pixeldrain";
        } else if (host === "turbo.cr" && /^(?:embed|v|d)$/.test(kind) && /^[\w-]+$/.test(id)) {
            name = "Turbo";
            kind = "embed";
        } else if (host === "cyberdrop.cr" && /^[ef]$/.test(kind) && /^[\w.-]+$/.test(id)) {
            name = "Cyberdrop";
            kind = "e";
        } else {
            return this.directClip(url);
        }
        var origin = "https://" + host;
        return {
            name: name, origin: origin, url: origin + "/" + kind + "/" + id,
            album: album, folder: name === "Gofile" || name === "Pixeldrain", key: name + ":" + kind + ":" + id,
        };
    }

    sizeLabel(bytes) {
        var mib = Number(bytes) / 1048576;
        if (!isFinite(mib) || mib <= 0) return "";
        return mib >= 1024 ? (mib / 1024).toFixed(2).replace(".", ",") + " GiB"
            : mib.toFixed(1).replace(".", ",") + " MiB";
    }

    imageUrl(value) {
        return forumImage(value);
    }

    rememberImage(store, key, value) {
        if (!value || !key) return;
        var keys = Object.keys(store);
        if (keys.length >= 150 && !store[key]) delete store[keys[0]];
        store[key] = value;
    }

    mediaHeaders(player) {
        return { "Referer": player.url, "Origin": player.origin, "User-Agent": UA };
    }

    async external(player, url, data) {
        var page = url.split("?")[0] === player.url;
        var headers = page ? { "User-Agent": UA } : this.mediaHeaders(player);
        headers["Accept"] = page ? "text/html,application/xhtml+xml" : "application/json";
        if (data) headers["Content-Type"] = "application/json";
        var res;
        try {
            res = data ? await this.client.post(url, headers, data) : await this.client.get(url, headers);
        } catch (e) {
            var offline = new Error(player.name + " non risponde. Controlla la connessione e riprova.");
            offline.status = 0;
            throw offline;
        }
        var code = Number(res && (res.statusCode || res.status)) || 0;
        if (code < 200 || code >= 300) {
            var message = player.name + " ha risposto con errore " + code + ".";
            if (code === 404 || code === 410) message = "Il contenuto non è più disponibile su " + player.name + ".";
            if (code === 429) message = "Troppe richieste a " + player.name + ". Riprova più tardi.";
            var failure = new Error(message);
            failure.status = code;
            throw failure;
        }
        var body = res && res.body != null ? String(res.body) : "";
        if (page) return body;
        try { return JSON.parse(body); } catch (e) {
            throw new Error(player.name + " non ha restituito i dati di riproduzione.");
        }
    }

    jsValue(html, name) {
        var match = html.match(new RegExp("\\bvar\\s+" + name + "\\s*=\\s*(\"(?:[^\"\\\\]|\\\\.)*\")"));
        if (!match) return "";
        try { return String(JSON.parse(match[1]) || ""); } catch (e) { return ""; }
    }

    async previewInfo(player) {
        var info = {};
        if (player.name === "Cyberdrop") {
            var slug = player.url.split("/").pop();
            var details = await this.external(player,
                "https://api.cyberdrop.cr/api/file/info/" + encodeURIComponent(slug));
            if (details && /^video\//i.test(details.type || "")) {
                info.thumb = this.imageUrl(details.thumbnail_url);
                info.size = this.sizeLabel(details.size);
            }
            return info;
        }
        var page = this.player(player.url);
        if (page.name === "Turbo") page.url = page.url.replace("/embed/", "/v/");
        var html = await this.external(page, page.url);
        var doc = new Document(html);
        var meta = doc.selectFirst('meta[property="og:image"]');
        if (meta) info.thumb = this.imageUrl(meta.attr("content"));
        if (page.name === "Filester") {
            var title = (html.match(/<title>([^<]*)<\/title>/i) || [])[1] || "";
            var attachment = this.attachmentLabel(page, title);
            if (attachment) return { attachment: attachment };
        }
        if (page.name === "Turbo") {
            var poster = html.match(/\bdata-poster=["']([^"']+)["']/i);
            if (poster) info.thumb = this.imageUrl(/^\/(?!\/)/.test(poster[1]) ? page.origin + poster[1] : poster[1]) || info.thumb;
            for (var field of doc.select("div.metarow span")) {
                var value = String(field.text || "").trim();
                if (/^\d+:[0-5]\d(?::[0-5]\d)?$/.test(value)) info.duration = value;
                if (/^\d{2,5}[×x]\d{2,5}$/.test(value)) info.resolution = value;
                if (/^[\d.,]+\s*[KMG]i?B$/i.test(value)) info.size = value;
            }
        } else {
            var size = html.match(/>\s*([\d.,]+\s*[KMG]i?B)\s*</i);
            if (size) info.size = size[1];
            if (page.name === "Bunkr") {
                    info.thumb = this.imageUrl(this.jsValue(html, "videoCoverUrl")) || info.thumb;
            }
        }
        return info;
    }

    async turbo(player) {
        var html = await this.external(player, player.url);
        var poster = html.match(/\bdata-poster=["']([^"']+)["']/i);
        if (poster) this.rememberImage(this._posters, player.url, this.imageUrl(poster[1]));
        var match = html.match(/\bconst\s+vvid\s*=\s*['"]([\w-]+)['"]/);
        if (!match) throw new Error("Turbo non ha restituito l'identificativo del filmato.");
        var data = await this.external(player, player.origin + "/api/sign?v=" + encodeURIComponent(match[1]));
        return data && data.success ? data.url : "";
    }

    async bunkr(player) {
        var html = await this.external(player, player.url);
        var file = this.jsValue(html, "jsCDN");
        var service = this.jsValue(html, "signUrl");
        var type = this.jsValue(html, "jsType");
        var poster = this.imageUrl(this.jsValue(html, "videoCoverUrl"));
        this.rememberImage(this._posters, player.url, poster);
        if (!/^video\//i.test(type)) throw new Error("Questa pagina di Bunkr non contiene un file video disponibile.");
        var match = file.match(/^https:\/\/[a-z0-9.-]+\.cdn\.cr(\/[^?#\s]+)$/i);
        if (!match || !/^https:\/\/[a-z0-9.-]+\.cdn\.cr\/sign$/i.test(service)) {
            throw new Error("Bunkr non ha restituito le informazioni del lettore.");
        }
        var path = match[1];
        try { path = decodeURIComponent(path); } catch (e) {}
        var data = await this.external(player, service + "?path=" + encodeURIComponent(path));
        if (!data || !data.token || !data.ex) return "";
        return file + "?token=" + encodeURIComponent(data.token) + "&ex=" + encodeURIComponent(data.ex);
    }

    async filester(player) {
        var known = this.attachmentLabel(player, player.url) || this._attachments[player.key];
        if (known) throw new Error(known + ": questo file non è un video.");
        var slug = player.url.split("/").pop();
        var data = await this.external(player, player.origin + "/v2/api/public/view", { file_slug: slug });
        var label = this.attachmentLabel(player, data && data.file);
        if (label) {
            this._attachments[player.key] = label;
            throw new Error(label + ": questo file non è un video.");
        }
        if (!data || !data.success || !data.file || !data.token || !data.server) return "";
        var server = String(data.server).replace(/\/+$/, "");
        if (!/^https:\/\/[a-z0-9.-]+\.cdn\.cr$/i.test(server)) return "";
        return server + "/v2/" + data.file + "?token=" + encodeURIComponent(data.token);
    }

    async cyberdrop(player) {
        var slug = player.url.split("/").pop();
        var info = await this.external(player,
            "https://api.cyberdrop.cr/api/file/info/" + encodeURIComponent(slug));
        if (!info || !/^video\//i.test(String(info.type || ""))) {
            throw new Error("Questo elemento di Cyberdrop non è un video disponibile.");
        }
        if (!/^https:\/\/api\.cyberdrop\.cr\//i.test(String(info.auth_url || ""))) {
            throw new Error("Cyberdrop non ha restituito l'indirizzo del lettore.");
        }
        this.rememberImage(this._posters, player.url, this.imageUrl(info.thumbnail_url));
        var size = this.sizeLabel(info.size);
        if (size) this._sizes[player.url] = size;
        var result = await this.external(player, info.auth_url);
        return result && result.url ? result.url : "";
    }

    async getVideoList(url) {
        const direct = inlineVideo(url);
        if (direct) return [{ url: direct, originalUrl: direct, quality: "Originale", headers: this.getHeaders() }];
        var raw = String(url || "");
        if (raw.indexOf("%3A") >= 0 || raw.indexOf("%3a") >= 0) {
            try { raw = decodeURIComponent(raw); } catch (e) {}
        }
        var player = this.player(raw);
        if (player && player.direct) return this.directStreams(player);
        if (!player) throw new Error("Il forum non ha fornito un collegamento video utilizzabile.");
        if (player.folder) throw new Error("Apri la cartella con l’estensione Gofile e scegli un video.");
        if (player.album) throw new Error("Apri la scheda della discussione e scegli un video dell'album.");
        var file;
        if (player.name === "Turbo") file = await this.turbo(player);
        else if (player.name === "Bunkr") file = await this.bunkr(player);
        else if (player.name === "Filester") file = await this.filester(player);
        else if (player.name === "Cyberdrop") file = await this.cyberdrop(player);
        if (!file || !/^https:\/\/[^\s]+$/i.test(file)) {
            throw new Error(player.name + " non ha dato un indirizzo video valido.");
        }
        // Questi lettori offrono il file originale, non un elenco di risoluzioni.
        return [{
            url: file,
            originalUrl: player.url,
            quality: player.name + " · Originale" + (this._sizes[player.url] ? " · " + this._sizes[player.url] : ""),
            headers: this.mediaHeaders(player),
        }];
    }
}
''',
    ),
  ),
};
