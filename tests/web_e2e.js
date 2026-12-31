// Dwie karty z wyeksportowaną grą: host i gość. Uruchamiane przez run_e2e.sh.
const fs = require('fs');
const http = require('http');
const path = require('path');
const { chromium } = require('playwright');
const { PeerServer } = require('peer');

const [web, shots] = process.argv.slice(2);
const HTTP_PORT = 18080;
const PEER_PORT = 18081;
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm' };

async function main() {
	PeerServer({ host: '127.0.0.1', port: PEER_PORT, path: '/' });
	http.createServer((request, response) => {
		const url = new URL(request.url, 'http://localhost');
		const file = path.join(web, path.basename(url.pathname) || 'index.html');
		if (!fs.existsSync(file)) return response.writeHead(404).end();
		let body = fs.readFileSync(file);
		const role = url.searchParams.get('role');
		if (role) {
			const args = ['--', `--role=${role}`,
				`--signaling=ws://127.0.0.1:${PEER_PORT}/peerjs?key=peerjs`];
			body = body.toString().replace('"args":[]', `"args":${JSON.stringify(args)}`);
		}
		response.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream' });
		response.end(body);
	}).listen(HTTP_PORT, '127.0.0.1');

	const browser = await chromium.launch({
		args: ['--disable-features=WebRtcHideLocalIpsWithMdns', '--disable-renderer-backgrounding',
			'--disable-background-timer-throttling', '--use-gl=swiftshader', '--enable-unsafe-swiftshader'],
	});
	const context = await browser.newContext({ viewport: { width: 960, height: 540 } });

	const play = async (role) => {
		const page = await context.newPage();
		let failed = false;
		const done = new Promise((resolve) => {
			const timeout = setTimeout(() => resolve(false), 180000);
			page.on('console', async (message) => {
				const text = message.text();
				if (text.startsWith('SHOT ')) {
					if (shots) await page.screenshot({ path: path.join(shots, `${text.slice(5)}.png`) }).catch(() => {});
					return;
				}
				console.log(`[${role}] ${text}`);
				// Błąd skryptu nie zatrzymuje gry, więc szukamy go w konsoli.
				if (/SCRIPT ERROR|BŁĄD/.test(text)) failed = true;
				if (text.includes('KONIEC OK')) {
					clearTimeout(timeout);
					resolve(!failed);
				}
			});
		});
		await page.goto(`http://127.0.0.1:${HTTP_PORT}/index.html?role=${role}`);
		return done;
	};

	const results = await Promise.all([play('host'), play('guest')]);
	await browser.close();
	const ok = results.every(Boolean);
	console.log(ok ? 'E2E: OK' : 'E2E: BŁĄD');
	process.exit(ok ? 0 : 1);
}

main();
