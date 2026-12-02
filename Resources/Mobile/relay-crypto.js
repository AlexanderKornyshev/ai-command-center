'use strict';

const RelayCrypto = (() => {
    const utf8 = new TextEncoder();
    const decoder = new TextDecoder();
    const curve = { name: 'ECDH', namedCurve: 'P-256' };

    function base64(data) {
        const bytes = new Uint8Array(data);
        let text = '';
        for (let i = 0; i < bytes.length; i += 8192) {
            text += String.fromCharCode(...bytes.subarray(i, i + 8192));
        }
        return btoa(text);
    }

    function bytes(value) {
        return Uint8Array.from(atob(value.replace(/-/g, '+').replace(/_/g, '/')), (character) => character.charCodeAt(0));
    }

    function url64(data) {
        return base64(data).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    }

    async function identity() {
        const pair = await crypto.subtle.generateKey(curve, false, ['deriveBits']);
        const raw = new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey));
        const compressed = raw.slice(0, 33);
        compressed[0] = 2 + (raw[64] & 1);
        const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', compressed));
        const fingerprint = Array.from(hash.slice(0, 6), (byte) => byte.toString(16).padStart(2, '0')).join('').toUpperCase();
        return { key: pair.privateKey, publicKey: url64(compressed), fingerprint };
    }

    async function keys(privateKey, publicKey, host, device) {
        const peer = await crypto.subtle.importKey('raw', bytes(publicKey), curve, false, []);
        const secret = await crypto.subtle.deriveBits({ name: 'ECDH', public: peer }, privateKey, 256);
        const material = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveKey']);
        const derive = (direction, usage) => crypto.subtle.deriveKey({
            name: 'HKDF', hash: 'SHA-256', salt: utf8.encode('buro-relay-v1'),
            info: utf8.encode(host.toLowerCase() + ':' + device.toLowerCase() + ':' + direction)
        }, material, { name: 'AES-GCM', length: 256 }, false, [usage]);
        const [request, response] = await Promise.all([derive('request', 'encrypt'), derive('response', 'decrypt')]);
        return { request, response };
    }

    async function seal(frame, key) {
        const nonce = crypto.getRandomValues(new Uint8Array(12));
        const encrypted = new Uint8Array(await crypto.subtle.encrypt(
            { name: 'AES-GCM', iv: nonce }, key, utf8.encode(JSON.stringify(frame))
        ));
        const combined = new Uint8Array(nonce.length + encrypted.length);
        combined.set(nonce);
        combined.set(encrypted, nonce.length);
        return base64(combined);
    }

    async function open(frame, key) {
        const combined = bytes(frame);
        const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: combined.slice(0, 12) }, key, combined.slice(12));
        return JSON.parse(decoder.decode(plain));
    }

    const encodeBody = (body) => base64(utf8.encode(JSON.stringify(body)));
    const decodeBody = (body) => JSON.parse(decoder.decode(bytes(body)));
    return { identity, keys, seal, open, encodeBody, decodeBody, bytes, url64 };
})();

if (typeof module !== 'undefined') module.exports = RelayCrypto;
