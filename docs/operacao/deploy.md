# Guia de deploy da app (Figaro)

Como pôr uma versão nova da app no servidor, como testar uma versão do `dev`, o que verificar depois, e o que fazer quando alguma coisa corre mal.

Escrito a 23/10/2026, no fim da fase 1 da infra ([ESTADO](../../infra/planning/fase_1/ESTADO.md)).

**Regra deste guia:** cada alteração a um playbook atualiza este guia no mesmo commit.

---

## Antes de começar

- **Máquina:** o Mac mini. O Ansible, o Vault e os ficheiros das imagens estão lá.
- **Rede:** o Mac mini ligado por cabo ao router da loja. O servidor (`10.77.0.10`) só existe nessa rede.
- **Terminal:** a app Terminal do macOS.
- **Pasta dos comandos do Ansible:** `~/business/da_ciaramella/infra/daciaramella-infra/ansible`. O Ansible só lê o `ansible.cfg` da pasta onde estás.

```sh
cd ~/business/da_ciaramella/infra/daciaramella-infra/ansible
```

Os comandos `ansible-playbook` abrem o Vault sozinhos, com a password do Porta-chaves. Nunca mostram segredos no ecrã.

---

## Quando fazer um deploy

| Onde | Quando |
|---|---|
| **Servidor de testes, na bancada** (`janela_ativa: false` no `vars.yml`) | A qualquer hora. |
| **Loja** (`janela_ativa: true`) | **À segunda de manhã** (D7), com a terça de reserva, para haver dois dias de loja fechada para validar. O `deploy.yml` só aceita das 01:00 às 06:00 e à segunda e à terça o dia todo. |

- **Nunca entre as 04:15 e as 04:45:** é a hora do backup, e o `deploy.yml` recusa.
- **Fora da janela**, só com um motivo. Acrescenta `-e fora_da_janela=sim` e escreve o motivo no commit.

---

## No dia a dia, antes de uma versão

- **A app não corre no Mac** (D2). No Mac só correm os testes, com um Postgres temporário. No repositório da app:

  ```sh
  ops/testar.sh                                        # todos os testes
  ops/testar.sh npm run test:server -- src/dominio/comandas.test.ts -t 'padrão'   # só alguns
  ```

- **Para ver a app a funcionar**, põe uma versão de teste no servidor (secção "Testar uma versão do dev", abaixo).

---

## Um deploy de uma versão nova, passo a passo

### 1. A versão no GitHub

1. Junta o `dev` à `main` com um *pull request* no GitHub.
2. Cria a *tag* da versão no último commit da `main`: no GitHub, **Releases → Draft a new release → Choose a tag → `v0.2.0` → Target: `main` → Publish**. Ou, no repositório da app:

   ```sh
   gh release create v0.2.0 --target main --title "v0.2.0" --notes "O que mudou."
   ```

### 2. Construir as imagens

No repositório da infra:

```sh
cd ~/business/da_ciaramella/infra/daciaramella-infra
infra/scripts/construir.sh --release v0.2.0
```

1. Vai buscar a *tag* ao GitHub e recusa se ela não estiver na `main`.
2. Tira uma cópia limpa, sem tocar na tua pasta da app.
3. Corre os testes. **Se algum falhar, para, e não constrói nada.**
4. Constrói as imagens para o servidor (Intel): a app, o backup e as etiquetas (o programa da impressora de etiquetas,
   desde a melhoria 7 da app). Deixa-as em `~/daciaramella-releases/daciaramella-v0.2.0.tar.zst`. Uma versão de antes da
   melhoria 7 não tem a das etiquetas, e o fim do `construir.sh` avisa.

Demora 1 a 2 minutos. No fim mostra:

```text
Pronto: …/daciaramella-v0.2.0.tar.zst (109M)
  modo release · etiqueta v0.2.0 · commit … · 1 min 8 s
  deploy: app_tag: v0.2.0 no vars.yml (D10)
```

### 3. Escolher a versão no `vars.yml`

Em `ansible/inventario/group_vars/loja/vars.yml`:

```yaml
app_tag: v0.2.0
```

### 4. Ver o que vai acontecer, sem mudar nada

```sh
cd ~/business/da_ciaramella/infra/daciaramella-infra/ansible
ansible-playbook playbooks/deploy.yml --check --diff
```

- No início, a tarefa **"O que vai acontecer"** diz o caso. Para uma versão nova: `Troca: v0.1.0 → v0.2.0`.
- O `--diff` mostra o que muda no `compose.yml` e no `Caddyfile`. Os segredos nunca aparecem.
- No fim tem de dizer `failed=0`.

### 5. O deploy

```sh
ansible-playbook playbooks/deploy.yml
```

O que ele faz, por ordem:

1. **Verificações, que não mexem em nada:**
   - a validação da configuração;
   - a janela (só na loja);
   - a versão atual está saudável;
   - há 5 GB livres;
   - a versão pedida existe.
2. **As imagens:** envia-as para o servidor, só as que faltarem.
3. **O backup cifrado normal**, enviado para a R2.
4. **O pacote atual** (`compose.yml`, `.env`, `Caddyfile`, `rclone.conf`) fica guardado em `anterior/`.
5. **A cópia da base de dados:** para a app uns segundos e copia a base de dados para `rollback_<versão atual>`.
6. **A troca:** arranca a versão nova e espera que fique `healthy` e responda por HTTPS.

Demora cerca de 1 minuto. **Correu bem** quando acaba com:

```text
"Troca feita: v0.1.0 → v0.2.0. A cópia rollback_v0.1.0 fica até ao próximo deploy. Fazer agora a lista de verificação (P9)."
… failed=0
```

**Se a versão nova falhar ao arrancar, volta sozinho** à versão anterior, com a base de dados e a configuração de antes, e termina com erro:

```text
"O deploy de v0.2.0 falhou em «…» e voltou sozinho para a v0.1.0, com a BD e a configuração de antes. …
 Logs da app: ~/daciaramella-releases/logs/deploy-….log"
```

Nesse caso, vê "Se alguma coisa correr mal", mais abaixo.

### 6. A lista de verificação (cerca de 5 minutos)

Na secção seguinte.

### 7. O commit

**Só se o deploy e a lista correram bem** (D10). No repositório da infra:

```sh
git add ansible/inventario/group_vars/loja/vars.yml
git commit -m "Deploy v0.2.0"
```

Se o deploy falhou e voltou sozinho, **repõe o `app_tag` antigo** no `vars.yml` e não commites.

---

## A lista de verificação, depois de cada deploy

No PC do balcão. Na bancada, é o Mac mini a fazer de balcão.

1. Abre `https://app.figaro.local`. Tem de abrir **sem aviso de certificado**.
2. Entra na **Gestão** (`/management/login`).
3. No **balcão**, cria uma comanda em modo teste e vê-a aparecer na **cozinha**, em tempo real.
4. **Imprime o talão.**
5. Em **Sistema → Moloni**, confirma que a ligação está viva.
6. Em **Sistema → Impressora**, a parte **Etiquetas** diz «Pronta (rolo 29)» (o `etiquetas_rolo` do `vars.yml`). Com a impressora de etiquetas
   desligada, diz «sem impressora na USB», e o resto da app funciona na mesma.
7. No Terminal, na pasta `ansible/`:

   ```sh
   ansible loja -b -a 'tail -3 /opt/daciaramella/deploys.log'
   ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml exec -T backup cat /backups/ultimo-backup.json'
   ```

   A última linha do `deploys.log` tem de ser a do teu deploy (`troca … ok`), e o último backup tem de dizer `"upload":"ok"`.

**Se algum ponto falhar**, ainda na mesma noite e antes de a loja abrir, usa o `repor-copia.yml` (abaixo).

---

## Testar uma versão do `dev` no servidor

Para ver uma mudança a funcionar antes de a juntar à `main`. Só no servidor de testes.

1. Faz o commit no `dev` da app. O que não estiver commitado não entra.
2. Constrói:

   ```sh
   cd ~/business/da_ciaramella/infra/daciaramella-infra
   infra/scripts/construir.sh --test
   ```

   A etiqueta é a data e a hora, por exemplo `dev-2026-10-23-1638`.
3. Faz o deploy **sem mexer no `vars.yml`**:

   ```sh
   cd ansible
   ansible-playbook playbooks/deploy.yml -e app_tag=dev-2026-10-23-1638
   ```

   O `-e` (*extra vars*) passa a versão só para este comando.
4. Para voltar à versão oficial, a do `vars.yml`, corre o deploy sem `-e`:

   ```sh
   ansible-playbook playbooks/deploy.yml
   ```

   Se a versão oficial for de antes da melhoria 7 da app (a `v0.1.0` é), não tem a imagem das etiquetas. Junta
   `-e etiquetas_ativa=false`, senão o deploy recusa antes de mexer em nada. Se for da melhoria 7 mas de antes do
   rolo de 29 mm (P5), o programa das etiquetas não conhece o `etiquetas_rolo: 29` e não arranca: junta
   `-e etiquetas_rolo=62red`, senão a troca falha e volta sozinha à versão que estava.

Os dois deploys são trocas normais, com a cópia da base de dados e a reposição automática.

---

## O que o `deploy.yml` pode responder

| Mensagem em "O que vai acontecer" | O que quer dizer |
|---|---|
| `Instalação da v…` | Ainda não havia app no servidor. Instala, sem cópia (não há nada para guardar). |
| `Troca: v… → v…` | Outra versão, ou a mesma com outra configuração. Faz a cópia da base de dados e a troca. |
| `Nada a fazer: o servidor já está na v…` | Já está tudo como pedido. Não para a app nem faz cópia. |
| `Reparar a v…` | A mesma versão, mas falta uma imagem ou um serviço está parado. Envia o que faltar e volta a arrancar, sem cópia da base de dados. |

E quando recusa sem mexer em nada:

| Mensagem | O que fazer |
|---|---|
| `Fora da janela de manutenção` | Esperar pela janela, ou `-e fora_da_janela=sim`, com um motivo. |
| `Entre as 04:15 e as 04:45 corre o backup` | Esperar uns minutos. |
| `A versão atual (…) não está saudável` | Ver primeiro porquê (logs, "Comandos de consulta"). Para avançar mesmo assim: `-e forcar=sim`. |
| `Só há … GB livres` | Libertar espaço no servidor antes do deploy. |
| `As imagens … não estão no servidor, e falta daciaramella-….tar.zst` | Correr primeiro o `construir.sh` dessa versão. |
| `Esta versão não tem a imagem das etiquetas` | É de antes da melhoria 7 da app. Para a instalar: `-e etiquetas_ativa=false`. |

---

## Se alguma coisa correr mal

| Situação | O que fazer |
|---|---|
| **O `construir.sh` falhou nos testes** | Corrigir no `dev`, juntar à `main` e fazer uma *tag* nova. Para repetir só esses testes: `ops/testar.sh npm run test:server -- <ficheiro> -t '<padrão>'`. |
| **O deploy falhou e voltou sozinho** | O servidor está na versão anterior, com os dados de antes. Ler o log em `~/daciaramella-releases/logs/`, corrigir e fazer outra versão. Repor o `app_tag` antigo no `vars.yml`. A base de dados da tentativa ficou como `falhado_<versão>`; o deploy seguinte avisa que ela existe. |
| **O deploy falhou e a versão anterior também não arranca** | O playbook para e mostra o estado dos contentores e das bases de dados. **Não corras mais nada às cegas.** Vê "Recuperar à mão", abaixo. |
| **Um problema descoberto na mesma noite, antes de a loja abrir** | `ansible-playbook playbooks/repor-copia.yml`: volta à versão anterior **e aos dados de antes do deploy**. |
| **Um problema descoberto depois de a loja abrir** | **Não reponhas a cópia: apagaria as vendas do dia.** Ou corriges e fazes uma versão nova, ou fazes o deploy da versão anterior (`app_tag` anterior no `vars.yml`, e `deploy.yml`). Isso troca só a imagem e mantém os dados. |
| **Faturas erradas ou a mais** | Pausar a emissão (abaixo) e depois investigar. As vendas continuam e as faturas ficam em fila. |
| **A app não abre no browser** | `ansible-playbook playbooks/deploy.yml`. Se faltar alguma coisa ou um serviço estiver parado, ele diz `Reparar` e trata disso. |
| **A etiqueta não sai** (Operação → Etiquetas ou a etiqueta de teste) | Ver em **Sistema → Impressora → Etiquetas** o que diz o estado e carregar em **Verificar**. «sem impressora na USB»: o cabo, a impressora ligada e o LED do Editor Lite apagado. LED vermelho a piscar: o rolo, a tampa, ou o `etiquetas_rolo` do `vars.yml` diferente do rolo instalado; desligar e ligar a impressora. «não responde»: `ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml logs --tail 50 etiquetas'`. |
| **O servidor reiniciou** (por exemplo, um corte de luz) | Tudo volta sozinho em menos de um minuto. Se não voltar, `deploy.yml` (repara). |

### Repor a cópia (só na noite do deploy)

```sh
ansible-playbook playbooks/repor-copia.yml
```

1. Mostra a versão atual, a versão para onde volta, a hora da cópia e as comandas em cada lado.
2. **Recusa se houver comandas novas desde o deploy:** a loja já trabalhou, e repor apagaria essas vendas.
3. Pede-te que escrevas `sim`.
4. Volta à versão anterior com a cópia. A base de dados da versão nova fica como `substituido_<versão>`.
5. No fim, lembra-te de repor o `app_tag` anterior no `vars.yml` e de commitar.

A cópia só existe depois de um deploy que correu bem, e até ao deploy seguinte. Depois de um deploy que falhou e voltou sozinho, já não há cópia.

### Pausar ou retomar a emissão de faturas (a qualquer hora)

1. No `vars.yml`: `faturacao_emissao_ativa: 0` (para pausar) ou `1` (para retomar).
2. No Terminal:

   ```sh
   ansible-playbook playbooks/faturacao.yml
   ```

   Recria só a app, com cerca de 10 segundos sem serviço. Pode correr com a loja aberta.
3. Faz o commit do `vars.yml`, para o próximo deploy não voltar a ligar a emissão por engano.

### Recuperar à mão (quando nem a versão anterior arranca)

O playbook mostrou a lista de bases de dados. Os nomes dizem o que cada uma é:

| Base de dados | O que é |
|---|---|
| `daciaramella` | a que a app usa |
| `rollback_<versão>` | a cópia feita antes do deploy, com os dados de antes |
| `falhado_<versão>` | a da tentativa que falhou |
| `substituido_<versão>` | a que o `repor-copia.yml` tirou de uso |

1. Liga-te ao servidor e vê o estado:

   ```sh
   ssh mciaramella@10.77.0.10
   sudo docker compose -f /opt/daciaramella/compose.yml ps -a
   sudo docker compose -f /opt/daciaramella/compose.yml logs --tail 100 app
   ```

2. Se a app não arranca por causa da base de dados, há o backup cifrado da noite: na R2, em `teste_loja/` (ou `loja/`), e no volume `daciaramella_backups`. **Para restaurar é precisa a chave privada `age`, que não está no servidor.** O procedimento é "Restaurar um backup no servidor, a partir de um Mac" (abaixo).
3. Antes de mexer em bases de dados à mão, para e pede ajuda. Uma reposição mal feita pode apagar dados.

---

## Comandos de consulta (não mudam nada)

Na pasta `ansible/`:

```sh
# Os contentores e o estado deles
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml ps'

# As últimas linhas do registo dos deploys
ansible loja -b -a 'tail -5 /opt/daciaramella/deploys.log'

# O último backup
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml exec -T backup cat /backups/ultimo-backup.json'

# O programa das etiquetas: o estado (healthy) e as últimas linhas do log. O que ele vê na USB está em
# Sistema → Impressora → Etiquetas.
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml ps etiquetas'
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml logs --tail 30 etiquetas'

# As bases de dados que existem
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml exec -T postgres psql -U daciaramella -d postgres -c "\l"'

# A app responde? (no Mac mini, com o /etc/hosts da bancada)
curl https://app.figaro.local/health
```

O `/health` tem de responder `{"ok":true,"db":true}`.

---

## Onde está cada coisa

| Onde | O quê |
|---|---|
| **Servidor**, `/opt/daciaramella/` | `compose.yml`, `.env` (segredos, 0600), `Caddyfile`, `rclone/rclone.conf` (segredos, 0600), `anterior/` (o pacote da versão anterior), `caddy/` (inclui a raiz do HTTPS) e `deploys.log`. A pasta `releases/` só tem ficheiros durante um deploy. **O servidor nunca tem o código da app.** |
| **Mac mini**, `~/daciaramella-releases/` | os ficheiros das imagens de cada versão (`daciaramella-<versão>.tar.zst` e `.sha256`), as imagens de base (`base-<data>.tar.zst`), o certificado público do HTTPS (`caddy-raiz.crt`) e os logs dos deploys que falharam (`logs/`). Os ficheiros antigos podem apagar-se à mão: o servidor guarda as 3 últimas versões. |
| **Repositório da infra** (Git) | os playbooks (`ansible/playbooks/`), os modelos (`ansible/modelos/`), o `vars.yml` com a versão em produção, e o Vault cifrado (`vault.yml` e `vault_caddy.yml`). |
| **Segredos** | no Vault (cifrado no Git). A password do Vault está no Porta-chaves do Mac mini e no cofre de passwords pessoal. |
| **Backups** | todas as noites às 04:30 e antes de cada deploy: cifrados com a chave pública `age`, no volume do servidor e na R2 (`teste_loja/` na bancada, `loja/` na loja). |

---

## Os playbooks, de relance

| Comando | Para quê |
|---|---|
| `ansible-playbook playbooks/base.yml` | A base do servidor: SSH, firewall, Docker, fuso, pastas e as chaves dos Macs. Raramente. |
| `ansible-playbook playbooks/deploy.yml` | Instalar, trocar de versão ou reparar. |
| `ansible-playbook playbooks/repor-copia.yml` | Voltar atrás com os dados, na noite do deploy. |
| `ansible-playbook playbooks/faturacao.yml` | Pausar ou retomar a emissão de faturas. |
| `infra/scripts/construir.sh --release <tag>` ou `--test` | Construir as imagens da app (no Mac). |
| `infra/scripts/imagens-base.sh` | Trazer o Postgres e o Caddy (raramente, quando se atualizam). |
| `infra/scripts/guardar-raiz-caddy.sh` | Guardar a raiz do HTTPS no Vault (uma vez, depois da primeira instalação). |

Qualquer `ansible-playbook` aceita `--check --diff` para ver o que faria sem mudar nada.

---

## Instalar do zero

**Quando:** um servidor novo (a loja), ou recomeçar o servidor de testes.

**Apaga tudo o que está no servidor:** a base de dados (com as cópias `rollback_…`), os backups do disco e a configuração. As imagens ficam. Os backups na R2 também ficam (90 dias).

O servidor tem de ter já o Ubuntu e o SSH do Mac a entrar. O `base.yml` confere o netplan pelo endereço MAC deste servidor: numa máquina diferente, recusa, e é preciso acertá-lo antes.

### 1. Antes de começar

- **A versão construída:** `~/daciaramella-releases/daciaramella-<versão>.tar.zst`, e `app_tag: <versão>` no `vars.yml` (secções 1 a 3 do deploy, acima).
- **A password inicial do admin, no NordPass.** É a `vault_admin_password_inicial` do Vault. Só conta no primeiro arranque, com a base de dados vazia: cria o utilizador `admin`. Se não estiver no NordPass, vê-a no Terminal, fora do VS Code. O comando mostra só essa linha:

  ```sh
  ansible-vault view inventario/group_vars/loja/vault.yml | grep admin_password_inicial
  ```

- **Num servidor de testes que já tem a app, se os dados interessarem:** o último backup tem de dizer `"upload":"ok"` (o comando está em "Comandos de consulta").

### 2. A base do servidor

```sh
ansible-playbook playbooks/base.yml --check --diff
ansible-playbook playbooks/base.yml
```

- Na primeira vez com a versão 2, o `--check` mostra as chaves SSH dos dois Macs a entrar no `authorized_keys`. Na do Mac mini, só muda o comentário do fim. Nas vezes seguintes, tudo dá `ok`.
- Como o `authorized_keys` muda, **mantém uma sessão SSH aberta ao lado** (o Termius `loja`) até ao fim.
- Correu bem quando acaba com `failed=0`.

### 3. Apagar (só num servidor que já tem a app)

No servidor, pelo SSH (o Termius `loja`, ou `ssh mciaramella@10.77.0.10`):

```sh
hostname      # tem de dizer elitedeskserver; noutra máquina, parar
sudo docker compose -f /opt/daciaramella/compose.yml down -v   # para a app e apaga os volumes: a base de dados, os backups do disco e o caddy_config
sudo rm -rf /opt/daciaramella
```

A pasta `/opt/daciaramella` é só do root: um `cd` para lá dá «Permission denied» (e `sudo cd` não existe). Por isso o `docker compose` leva o caminho do `compose.yml` com `-f`. Primeiro o `down -v`, que precisa desse ficheiro para encontrar os volumes; só depois o `rm -rf`.

**Nunca no Mac.** No Mac mini, o `down -v` apagaria os volumes da simulação antiga, que não se apagam. O `hostname` da primeira linha está lá para isso.

### 4. Outra vez a base, para recriar as pastas

```sh
ansible-playbook playbooks/base.yml
```

Só as pastas mudam (`changed=1`).

### 5. A instalação

```sh
ansible-playbook playbooks/deploy.yml --check --diff
```

A tarefa **"O que vai acontecer"** tem de dizer `Instalação da v…`, com a versão do `vars.yml`. Depois:

```sh
ansible-playbook playbooks/deploy.yml
```

- Envia as imagens que faltarem, escreve a configuração e arranca a app. Não faz cópia da base de dados, porque não há nada para guardar.
- **Correu bem** quando acaba com `failed=0` e a última linha do `deploys.log` diz `instalação v…`:

  ```sh
  ansible loja -b -a 'tail -1 /opt/daciaramella/deploys.log'
  ```

- A raiz do HTTPS volta a ser a mesma, porque vem do Vault. Os browsers que já confiavam nela continuam a confiar.
- A base de dados nova só tem o utilizador `admin`, com a password inicial.

### 6. Configurar a app

No PC do balcão (na bancada, é o Mac mini a fazer de balcão), pelo `docs/instalacao-loja.md` do repositório da app, secção "Configurar a app, por ordem".

**Para recuperar os dados de antes** (um servidor perdido, ou o de testes recomeçado com os dados de sempre), em vez de configurar: "Restaurar um backup no servidor, a partir de um Mac" (abaixo). Volta tudo, incluindo as contas e a configuração.

### 7. A lista de verificação e o commit

A lista de verificação de sempre (acima), depois da configuração. Se passar, o commit do `vars.yml` (secção 7 do deploy).

---

## Restaurar um backup no servidor, a partir de um Mac

**Quando:** a base de dados do servidor perdeu-se ou estragou-se, ou depois de "Instalar do zero", para ter os dados de volta.

**Substitui todos os dados do servidor pelos do backup.** As vendas feitas depois desse backup perdem-se. Em modo real, ainda não: o procedimento para depois da ativação fica com a contabilista (`docs/backup-restauro.md` da app, "Depois de um restauro").

**A chave privada nunca vai para o servidor.** O Mac descarrega o backup da R2 e decifra-o. O servidor só recebe o ficheiro decifrado, que tem o mesmo que a base de dados vai ter, e apaga-o no fim.

Ensaiado a 12/12/2026 no servidor de testes (melhoria 10 da app), logo depois de uma instalação do zero, com o backup das 04:30 desse dia. A pausa da emissão (passos 4 e 8) entrou no guia depois do ensaio.

**O que é preciso no Mac:**
- o Docker Desktop a correr e o repositório da app;
- a imagem das ferramentas, `figaro-drill:local`. O `ops/drill-restauro.sh` constrói-a; sem ela, na raiz do repositório da app, `docker build -f ops/backup/Dockerfile -t figaro-drill:local .`;
- a secção `[r2]` no `ops/rclone/rclone.conf` da app (`docs/backup-restauro.md`);
- a chave privada `age`, no NordPass.

Tudo no Terminal, **fora do VS Code** (a chave passa por ele).

### 1. Escolher o backup (no Mac, na raiz do repositório da app)

```sh
cd ~/business/da_ciaramella/system/daciaramella-system
docker run --rm -v "$PWD/ops/rclone:/config/rclone:ro" --entrypoint rclone figaro-drill:local \
  --config /config/rclone/rclone.conf lsl r2:daciaramella-backups/teste_loja | sort -k4 | tail -6
```

- Na loja, `loja` em vez de `teste_loja` (o `rclone_remote` do `vars.yml`).
- O nome tem a data e a hora: `daciaramella-AAAA-MM-DD_HHMMSS.dump.age`. Escolhe o último **com dados**. Um backup feito numa instalação acabada de fazer está vazio e é muito mais pequeno do que os outros.

### 2. Descarregar e decifrar (no Mac)

Troca `<NOME>` pelo nome escolhido:

```sh
umask 077
mkdir tmp/restauro
docker run --rm -v "$PWD/ops/rclone:/config/rclone:ro" -v "$PWD/tmp/restauro:/r" --entrypoint rclone figaro-drill:local \
  --config /config/rclone/rclone.conf copyto r2:daciaramella-backups/teste_loja/<NOME> /r/backup.dump.age
```

A chave: copia do NordPass só a linha `AGE-SECRET-KEY-1…`, cola-a quando aparecer o pedido e carrega Enter. Não aparece no ecrã. O comando é do `zsh`, a shell do Terminal do Mac.

```sh
read -rs "CHAVE?Cola a linha AGE-SECRET-KEY-1… e carrega Enter: "; print -r -- "${CHAVE//[[:space:]]/}" > tmp/restauro/age.key; unset CHAVE; echo
docker run --rm -v "$PWD/tmp/restauro:/r" --entrypoint age figaro-drill:local \
  -d -i /r/age.key -o /r/backup.dump /r/backup.dump.age; rm -f tmp/restauro/age.key
ls -l tmp/restauro
head -c 5 tmp/restauro/backup.dump; echo
```

- **Correu bem** quando o `ls` mostra `backup.dump.age` e `backup.dump`, sem a `age.key`, e o `head` mostra `PGDMP`.
- `no identity matched any of the recipients`: a chave não é a do par do servidor. **Para aqui**; não se mexe no servidor.

### 3. Enviar para o servidor (na pasta `ansible/`)

```sh
cd ~/business/da_ciaramella/infra/daciaramella-infra/ansible
ansible loja -b -m copy -a "src=$HOME/business/da_ciaramella/system/daciaramella-system/tmp/restauro/backup.dump dest=/root/restauro.dump mode=0600"
```

Tem de dar `CHANGED`.

### 4. Pausar a emissão de faturas

```sh
ansible-playbook playbooks/faturacao.yml -e faturacao_emissao_ativa=0
```

Recria a app com a emissão desligada. Assim, as faturas em fila no backup não saem antes de se ver a Moloni (passo 7). O `-e` não mexe no `vars.yml`.

### 5. Parar a app, restaurar e contar

```sh
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml stop app'
ansible loja -b -m shell -a 'docker compose -f /opt/daciaramella/compose.yml exec -T postgres pg_restore --clean --if-exists --no-owner -U daciaramella -d daciaramella < /root/restauro.dump'
ansible loja -b -a "docker compose -f /opt/daciaramella/compose.yml exec -T postgres psql -U daciaramella -d daciaramella -tAc \"select 'comandas: ' || count(*) from comandas union all select 'utilizadores: ' || count(*) from utilizadores union all select 'tarefas de faturação: ' || count(*) from outbox_faturas\""
```

- O `pg_restore` tem de dar `CHANGED` e `rc=0`, sem mensagens de erro.
- As contagens passam a ser as do backup. No ensaio de 12/12: 83 comandas, 1 utilizador e 64 tarefas de faturação.

### 6. Arrancar a app

```sh
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml start app'
ansible loja -b -a 'docker compose -f /opt/daciaramella/compose.yml ps'
```

A `app` aparece `Up`, primeiro com `health: starting` e depois `healthy`. A emissão continua desligada.

### 7. Ver no browser

- Entra com as contas **do backup**, com as senhas dessa altura. A password inicial do Vault já não conta. Senha do admin perdida: o `repor-admin` (`docs/instalacao-loja.md` da app).
- **Sistema → Moloni:** a ligação está viva. Se não estiver, entra outra vez.
- **Gestão:** os pedidos e as faturas do backup. A **cozinha** abre sem pedir o token outra vez.

### 8. Voltar a ligar a emissão

```sh
ansible-playbook playbooks/faturacao.yml
```

Volta ao `1` do `vars.yml`. As faturas em fila procuram o documento na Moloni pela referência antes de o criar, por isso as que já tinham saído não se repetem.

### 9. Apagar o ficheiro decifrado, nos dois lados

```sh
ansible loja -b -m file -a 'path=/root/restauro.dump state=absent'
rm -rf ~/business/da_ciaramella/system/daciaramella-system/tmp/restauro
```

O primeiro tem de dar `CHANGED`. Depois, `clear` e fechar o separador do Terminal.

---

## Quando o servidor for para a loja

1. No `vars.yml`: `janela_ativa: true` e `rclone_remote: r2:daciaramella-backups/loja`. Depois, `deploy.yml`: é uma troca de configuração, com cópia.
2. No Mac mini, apagar a linha da bancada do `/etc/hosts`:

   ```sh
   sudo sed -i '' '/app\.figaro\.local/d' /etc/hosts
   ```

3. Nos PCs Windows da loja, instalar o `caddy-raiz.crt` como autoridade de confiança. Isto fica para outra fase.
