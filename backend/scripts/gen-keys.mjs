// Prints fresh secrets for a .env file. Never commit the output.
import { generateKeyPairSync, randomBytes } from 'node:crypto';
const { privateKey } = generateKeyPairSync('ed25519');
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString().trim().replace(/\n/g, '\\n');
console.log(`DATA_KEYS=v1:${randomBytes(32).toString('base64')}`);
console.log(`HMAC_KEY=${randomBytes(32).toString('base64')}`);
console.log(`JWT_PRIVATE_KEY="${pem}"`);
