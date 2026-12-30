// Cria uma conta do site ou troca a senha de uma que já existe: npm run criar-acesso
// A senha é digitada aqui, sem aparecer, e só o hash vai para o banco.
import { randomBytes, scryptSync } from 'node:crypto'
import { createInterface } from 'node:readline/promises'
import { PrismaClient } from '@prisma/client'

const MINIMO = 10

function perguntarSenha(texto) {
	return new Promise((resolver, recusar) => {
		let senha = ''
		process.stdout.write(texto)
		process.stdin.setRawMode(true)
		process.stdin.resume()
		process.stdin.setEncoding('utf8')
		const fim = (acao) => {
			process.stdin.off('data', ler)
			process.stdin.setRawMode(false)
			process.stdin.pause()
			process.stdout.write('\n')
			acao()
		}
		const ler = (dados) => {
			for (const c of dados) {
				if (c === '\r' || c === '\n') return fim(() => resolver(senha))
				if (c === '\u0003') return fim(() => recusar(new Error('Cancelado.')))
				if (c === '\u007f' || c === '\b') senha = senha.slice(0, -1)
				else if (c >= ' ') senha += c
			}
		}
		process.stdin.on('data', ler)
	})
}

if (!process.stdin.isTTY) {
	console.error('Rode este comando direto no Terminal.')
	process.exit(1)
}

const db = new PrismaClient()
try {
	const rl = createInterface({ input: process.stdin, output: process.stdout })
	const email = (await rl.question('E-mail: ')).trim().toLowerCase()
	if (!/^\S+@\S+\.\S+$/.test(email)) throw new Error('E-mail inválido.')
	const atual = await db.usuario.findUnique({ where: { email } })
	if (atual) console.log(`Essa conta já existe (${atual.nome}): vou trocar a senha.`)
	const nome = atual?.nome ?? (await rl.question('Nome: ')).trim()
	rl.close()
	if (!nome) throw new Error('Informe o nome.')
	const senha = await perguntarSenha(`Senha (${MINIMO} caracteres ou mais): `)
	if (senha.length < MINIMO) throw new Error(`A senha precisa ter pelo menos ${MINIMO} caracteres.`)
	if ((await perguntarSenha('Repita a senha: ')) !== senha) throw new Error('As senhas não são iguais.')
	const salt = randomBytes(16).toString('hex')
	const senhaHash = `${salt}:${scryptSync(senha, salt, 64).toString('hex')}`
	await db.usuario.upsert({ where: { email }, create: { email, nome, senhaHash }, update: { senhaHash } })
	console.log(atual ? 'Senha trocada.' : 'Conta criada.')
} catch (e) {
	console.error(e instanceof Error ? e.message : e)
	process.exitCode = 1
} finally {
	await db.$disconnect()
}
