# P10 — Tailscale: os dois Macs chegam ao servidor

Estado: **adiado pelo dono a 12/12** ("o Tailscale vem depois, na fase dele"). Só as chaves dos dois Macs (passo 2 e a tarefa das chaves do passo 3) seguem antes, com a melhoria 10 da app · Depende de: P2, P6 · Bloqueia: nada · Executa: dono e agente (cada passo diz quem) · Máquinas: Mac mini e MacBook Pro → servidor, e a consola do Tailscale

## Objetivo

Decidido pelo dono a 27/11:

- **Os dois Macs fazem as mesmas coisas:** SSH, construir as imagens, Ansible e deploy. O MacBook Pro passa a ser um segundo posto, igual ao Mac mini.
- **Os dois Macs abrem a app pelo Tailscale**, em `https://app.figaro.local`. Muda a D11 do [ESTADO](../ESTADO.md).
- **No tailnet, os aparelhos do dono falam todos entre si, e o servidor só escuta.** O servidor recebe ligações na 22 (SSH) e na 443 (a app), e não abre ligação para nada.
- **A loja não muda.** Os PCs Windows continuam a chegar à app pelo router (D14).
- **Nomes curtos para o SSH e o Termius, nos dois Macs** (pedido do dono a 27/11). Escreve-se `ssh loja`, sem decorar IPs, ou clica-se no `loja` do Termius (passo 8).

## Como fica

```text
Mac mini ─────┐                                    ┌─ 22   SSH, Ansible e deploy
MacBook Pro ──┼── Tailscale ──► servidor (tag:loja) ┤
iPhone ───────┘   entre si: tudo                    └─ 443  a app (app.figaro.local)
                  servidor ──► ninguém

PC do balcão e da cozinha ── router ──► 10.77.0.10:443   (como hoje)
```

- **O tailnet** é a rede Tailscale da conta do dono. A 27/11, o `tailscale status` no Mac mini mostrava três aparelhos, todos dessa conta: o Mac mini, o MacBook Pro e o iPhone. Não tem mais ninguém.
- **A política do tailnet** (*policy file*) fica na consola do Tailscale, com uma cópia no Git em `infra/tailscale/politica.hujson`, como o export do router. Não tem segredos nem emails:

  ```jsonc
  {
    // A etiqueta do servidor. Só um administrador do tailnet (o dono) a pode dar a um aparelho.
    "tagOwners": { "tag:loja": ["autogroup:admin"] },

    "grants": [
      // Os aparelhos do dono falam todos entre si. O servidor fica de fora: um aparelho com etiqueta não conta como "self".
      { "src": ["autogroup:member"], "dst": ["autogroup:self"], "ip": ["*"] },

      // Os aparelhos do dono chegam ao servidor só na 22 (SSH) e na 443 (a app).
      { "src": ["autogroup:member"], "dst": ["tag:loja"], "ip": ["tcp:22", "tcp:443"] }
    ]

    // Nenhuma regra parte de tag:loja: o servidor não abre ligações para nada do tailnet.
  }
  ```

  - Tudo o que não está escrito fica proibido. As respostas às ligações que os Macs abrem passam, porque o Tailscale segue cada ligação.
  - **A 443 é guardada pela política, e não pelo `ufw`.** O Docker passa por cima do `ufw` nas portas que publica ([P2](P2-base-servidor.md), riscos). Sem esta política, qualquer aparelho do tailnet chegava a todas as portas publicadas do servidor.
- **SSH normal:** o OpenSSH do servidor, com as chaves e o `10-hardening.conf`. O "Tailscale SSH" fica desligado, porque seria outra porta de entrada, com regras próprias.
- **O servidor não usa o DNS do Tailscale** (`--accept-dns=false`). Continua a perguntar só ao router, como diz a tabela de saídas do plano geral.
- **O nome da app nos Macs.** A app abre pelo nome, e não pelo IP, por duas razões: o certificado do Caddy é para `app.figaro.local`, e a Moloni confere a origem dos pedidos por esse nome (`MOLONI_ORIGEM_GESTAO`).
  - O macOS não pergunta ao DNS os nomes `.local` (D14). Por isso, cada Mac leva uma linha no `/etc/hosts`, com o IP Tailscale do servidor.
  - Funciona também com o Mac mini ligado ao router: aí, o Tailscale vai direto pela rede local.
  - A linha da bancada no Mac mini (`10.77.0.10`, [P6](P6-primeira-instalacao.md) passo 4) é substituída por esta e deixa de ser para apagar quando o servidor for para a loja.
- **O Ansible passa a ligar-se pelo IP Tailscale do servidor**, nos dois Macs. O MacBook Pro está fora da rede da loja e não chega ao `10.77.0.10`.
  - Usa-se o IP, e não o nome do Tailscale, para não depender do DNS do Tailscale no Mac.
  - **A rede da loja fica como reserva.** A regra do `ufw` para `10.77.0.0/24` não sai. Se o Tailscale falhar, o Mac mini, ligado ao router, corre os comandos com `-e ansible_host=10.77.0.10`.

## O que o `base.yml` ganha (versão 2)

**A 12/12, só a tarefa das chaves ficou no `base.yml`.** As da Tailscale (o `python3-debian`, o repositório, o pacote, o serviço e a regra do `ufw`) saíram e voltam na fase do Tailscale. Estão no commit `ba58ab1`: `git show ba58ab1 -- ansible/playbooks/base.yml`. A chave de assinatura (`ansible/chaves/tailscale-apt.asc`) e a política (`infra/tailscale/`) ficam no Git, à espera.

- **O repositório apt da Tailscale** (`pkgs.tailscale.com`), pelo módulo `deb822_repository`. Tem o Ubuntu 26.04 (`resolute`): confirmado a 27/11.
  - A chave de assinatura está no Git, em `ansible/chaves/tailscale-apt.asc`, e vai dentro do ficheiro `.sources`. Não se descarrega a cada corrida. Impressão digital: `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868` (Tailscale Inc.).
  - O módulo precisa do `python3-debian` no servidor, por isso há uma tarefa que o instala antes.
- **O pacote `tailscale`**, com o `tailscaled` ativo e a arrancar com o servidor.
- **`ufw`: a 22/tcp a entrar pela interface `tailscale0`**, com o comentário `SSH tailscale`. A 443 não precisa de regra, por causa do Docker (ver acima).
- **As chaves SSH dos dois Macs**, pelo módulo `authorized_key` (coleção `ansible.posix`), com as chaves públicas em `ansible/chaves/`.
  - A tarefa só acrescenta chaves e nunca apaga as que lá estejam (`exclusive` desligado), para não haver o risco de trancar o acesso.
  - Para tirar uma chave (um Mac perdido, por exemplo), a tarefa leva `state: absent` para essa chave.
- **O `tailscale up` não entra no Ansible.** O login faz-se uma vez, pelo dono, no browser (passo 4). Sem chave de autenticação (*auth key*), não entra nada novo no Vault.

## Passos

### Passo 1 — a política no Tailscale (agente e dono)

1. **(agente)** Escrever `infra/tailscale/politica.hujson`, com a política de cima.
2. **(dono)** Na consola do Tailscale, em *Access controls*: guardar uma cópia da política de hoje (a de omissão, "todos com todos") e trocá-la toda pela do ficheiro. A consola valida a política ao guardar.
3. Isto tem de vir antes do passo 4. Sem a etiqueta na política, o `tailscale up --advertise-tags=tag:loja` é recusado.

### Passo 2 — as chaves públicas dos dois Macs (dono e agente)

1. **(dono)** No MacBook Pro: se não houver `~/.ssh/id_ed25519.pub`, criar a chave com `ssh-keygen -t ed25519`. Passar o `.pub` para o Mac mini, por AirDrop. É a parte pública da chave, não é segredo.
2. **(agente)** Pôr as duas chaves públicas em `ansible/chaves/mac-mini.pub` e `ansible/chaves/macbook-pro.pub`. O comentário do fim de cada chave (o email) passa a ser o nome do Mac, para o email não ir para o Git. A chave em si não muda.

### Passo 3 — o `base.yml` v2 (agente, com autorização do dono)

Corre a partir do Mac mini, ainda pela rede da loja (`10.77.0.10`).

1. **Ler sem mudar nada:** o `~/.ssh/authorized_keys` do `mciaramella` no servidor (só tem chaves públicas) e o `apt-cache policy tailscale`.
2. **Escrever as tarefas novas** (ver "O que o `base.yml` ganha").
3. **`ansible-playbook playbooks/base.yml --check --diff`.** Só pode mudar o que é novo. A chave do Mac mini já lá está: na linha dela, só pode mudar o comentário do fim.
4. **Correr a sério,** com uma sessão SSH aberta em paralelo, porque o `ufw` muda.
5. **Correr outra vez:** tem de dar `changed=0`.

### Passo 4 — o servidor entra no tailnet (dono, uma vez)

1. Do Mac mini: `ssh mciaramella@10.77.0.10` e, no servidor, `sudo tailscale up --advertise-tags=tag:loja --accept-dns=false`.
2. O comando mostra um link. Abri-lo no Mac, entrar na conta e aprovar.
3. Na consola do Tailscale, confirmar que o `elitedeskserver` aparece com a etiqueta `tag:loja` e com a expiração da chave desligada (*key expiry disabled*). Num aparelho com etiqueta, isto é o normal, e o servidor não perde o login ao fim de 180 dias.
4. Anotar o IP Tailscale do servidor (`tailscale ip -4`, no servidor). Não é segredo.

### Passo 5 — o Ansible pelo Tailscale (agente e dono)

1. **(agente)** No `inventario/loja.yml`, `ansible_host` passa a ser o IP Tailscale, com um comentário sobre a reserva (`-e ansible_host=10.77.0.10`).
2. **(dono, em cada Mac) A primeira ligação SSH pelo IP novo.** O SSH pergunta pela impressão digital do servidor, porque o endereço é novo. Só aceitar se for igual à de hoje, que se vê no Mac mini com `ssh-keygen -l -F 10.77.0.10`.
3. **(agente)** No `vault-pass.sh`, o comentário passa a dizer "o Porta-chaves do Mac" (os dois).

### Passo 6 — o MacBook Pro como segundo posto (dono, no MacBook Pro)

1. **Os dois repositórios, nas mesmas pastas do Mac mini:** `~/business/da_ciaramella/infra/daciaramella-infra` e `~/business/da_ciaramella/system/daciaramella-system`. O `construir.sh` conta com este caminho para a app.
2. **`brew install ansible zstd`.** Comparar as versões com as do Mac mini (`ansible --version` e `ansible-galaxy collection list community.docker`). Se forem diferentes, atualizar os dois Macs (`brew upgrade ansible`) até ficarem iguais.
3. **O Docker com `buildx`.** O MacBook Pro já tem o Docker, por causa do drill de restauro. O `docker buildx ls` tem de mostrar `linux/amd64`.
4. **A password do Vault no Porta-chaves**, no Terminal e fora do VS Code: `security add-generic-password -a daciaramella-infra -s ansible-vault -w`. O comando pede a password, que vem do cofre de passwords. São os mesmos nomes da entrada do Mac mini, que o `vault-pass.sh` procura.
5. **A raiz do Caddy:** copiar o `caddy-raiz.crt` do `~/daciaramella-releases/` do Mac mini (por AirDrop; é o certificado público). Instalá-lo no Porta-chaves do MacBook Pro (Sistema) e marcá-lo como "Confiar sempre" para SSL.
6. **O nome da app:** acrescentar ao `/etc/hosts` a linha `<IP Tailscale do servidor>  app.figaro.local` (com `sudo`).

### Passo 7 — o nome da app no Mac mini (dono)

No `/etc/hosts` do Mac mini, trocar a linha `10.77.0.10  app.figaro.local` pela do IP Tailscale do servidor.

### Passo 8 — nomes curtos para o SSH e o Termius (agente e dono, nos dois Macs)

O servidor só aceita chaves, por isso não há password de SSH para guardar: quem entra é a chave de cada Mac. A única password que se escreve lá dentro é a do `sudo`.

1. **(agente no Mac mini; dono no MacBook Pro) Acrescentar ao `~/.ssh/config` os três nomes.** O bloco do `github.com`, que já lá está, não muda:

   ```text
   # Servidor da loja, pelo Tailscale: o caminho normal (P10).
   Host loja
     HostName <IP Tailscale do servidor>
     User mciaramella
     IdentityFile ~/.ssh/id_ed25519
     AddKeysToAgent yes
     UseKeychain yes

   # Servidor da loja, pela rede da loja: a reserva. Só funciona com o Mac ligado ao router.
   Host loja-rede
     HostName 10.77.0.10
     User mciaramella
     IdentityFile ~/.ssh/id_ed25519
     AddKeysToAgent yes
     UseKeychain yes

   # Router da loja. Só funciona com o Mac ligado ao router (o router não está no tailnet).
   Host router
     HostName 10.77.0.1
     User admin
   ```

   - O ficheiro não tem segredos e é igual nos dois Macs.
   - O Ansible não usa estes nomes: o inventário tem o IP (passo 5), para não depender de um ficheiro de cada Mac.
2. **(dono, em cada Mac) Instalar o Termius, na versão grátis.** A versão grátis não sincroniza entre aparelhos ([documentação](https://docs.termius.com/keychain/sync-of-keys-and-passwords)): cada Mac tem a sua lista. Com três ligações, isso basta. Para sincronizar, é o Pro, pago.
3. **(dono, em cada Mac) Importar o `~/.ssh/config` no Termius** (*Hosts* → *New Host* → *Import*; ver a [documentação](https://termius.com/documentation/import-from-ssh-config)).
   - Ficam os três nomes, e um clique abre o terminal.
   - O Termius guarda uma cópia da chave privada no cofre dele, nesse Mac. Se a importação não trouxer a chave, juntá-la à mão.
4. **(dono) Na primeira ligação, o Termius pergunta pela impressão digital do servidor**, porque tem a sua própria lista. Só aceitar se for igual à que o Mac mini mostra com `ssh-keygen -l -F 10.77.0.10`.
5. **Passwords no Termius: decide o dono.** A recomendação é guardar lá só as ligações. A password do `sudo` está no Vault e no cofre de passwords, e a do router no cofre. Guardá-las no Termius faz mais uma cópia em cada Mac.

### Passo 9 — os documentos (agente)

- **[Guia de deploy](../../../../docs/operacao/deploy.md):**
  - "Antes de começar": os dois Macs, pelo Tailscale, e as regras novas (abaixo);
  - o `ssh loja` no lugar do IP, e o `ssh loja-rede` como reserva, pela rede da loja;
  - os três nomes do `~/.ssh/config`, para pôr num Mac novo;
  - o `/health` pelo Tailscale, a partir de qualquer um dos Macs;
  - em "Onde está cada coisa": o `~/daciaramella-releases/` de cada Mac, e a password do Vault no Porta-chaves dos dois;
  - em "Quando o servidor for para a loja": já não se apaga a linha do `/etc/hosts`.
- **[ESTADO](../ESTADO.md):** o registo deste P.

## Regras novas de operação (vão para o guia)

- **`git pull` antes de mexer no `app_tag` ou de fazer um deploy, e `push` logo a seguir ao commit.** Com dois Macs, um repositório atrasado faz deploy de uma versão antiga sem dar por isso.
- **Construir e fazer o deploy no mesmo Mac.** O ficheiro das imagens fica no `~/daciaramella-releases/` do Mac que as construiu.
  - Se as imagens já estiverem no servidor (uma das 3 últimas versões), o ficheiro não faz falta.
  - Os logs dos deploys que falharam ficam no Mac que os correu.
- **O `construir.sh --test` constrói a partir do `dev` local do Mac onde corre.** O `--release` vem sempre da `main` do GitHub, e por isso é igual nos dois Macs.

## Acessos (D18)

- **O MacBook Pro passa a decifrar o Vault sem perguntar,** como o Mac mini. Com a password no Porta-chaves dele, tudo o que lá corre como o dono decifra o Vault em silêncio, incluindo o Claude Code.
- **O agente não fica com nenhuma credencial da Tailscale.** O login do servidor é feito pelo dono, no browser, e não há chave de autenticação.
- **O Termius fica com uma cópia da chave SSH em cada Mac,** e com as passwords que o dono lá guardar (passo 8). Na versão grátis, essas cópias não saem do Mac.
- Os passos no MacBook Pro são do dono. Se o agente lá correr, as regras dos segredos do ESTADO são as mesmas.

## Aceitação

- **SSH pelo Tailscale:** do MacBook Pro em casa, fora da rede da loja, `ssh mciaramella@<IP Tailscale>` entra. O SSH por password continua recusado (`Permission denied (publickey)`).
- **O Ansible nos dois Macs:** no Mac mini e no MacBook Pro, `ansible loja -m ping` dá `pong`, e `ansible loja -b -a whoami` dá `root`.
- **Deploy do MacBook Pro:** o `deploy.yml` com a versão que está no servidor dá "Nada a fazer". O próximo deploy de uma versão `dev` faz-se a partir do MacBook Pro, com `construir.sh --test` lá.
- **A app nos dois Macs:** `https://app.figaro.local` abre sem aviso de certificado, e `curl https://app.figaro.local/health` dá `{"ok":true,"db":true}`.
- **O servidor só escuta:** no servidor, um `ping -c 3` ao IP Tailscale do Mac mini fica sem resposta.
- **Os aparelhos entre si:** do Mac mini, o `ping` ao IP Tailscale do MacBook Pro responde.
- **Fora de casa (o ensaio da D13):** com um Mac ligado só ao 5G do telemóvel, o SSH e a app funcionam.
- **A reserva:** do Mac mini ligado ao router, `ansible loja -m ping -e ansible_host=10.77.0.10` dá `pong`.
- **Os nomes curtos:** nos dois Macs, `ssh loja` entra no servidor. Do Mac mini ligado ao router, `ssh loja-rede` e `ssh router` também entram.
- **O Termius:** nos dois Macs, um clique no `loja` abre um terminal no servidor.
- **Reinício:** depois de reiniciar o servidor, o Tailscale volta sozinho, e o SSH pelo Tailscale entra.

## Riscos

- **Trancar o acesso** por um erro no `ufw`. Só se acrescenta uma regra, e a da rede da loja fica. A mitigação é a mesma do P2: o `--check --diff` antes, a sessão SSH aberta durante a corrida e, em último caso, a consola na bancada.
- **A política voltar à de omissão por engano:** todos os aparelhos do tailnet passavam a chegar a todas as portas publicadas do servidor, e o servidor aos Macs. A cópia em `infra/tailscale/politica.hujson` é a referência.
- **Um Mac perdido ou roubado** chega ao SSH (com a chave dele) e à app (com o login da app). Nesse caso, remove-se o aparelho na consola do Tailscale e tira-se a chave dele do servidor (`state: absent`).
- **O `--check` com o repositório novo:** em *check mode*, o repositório não é escrito, e a instalação do pacote falharia. Como no P2, as tarefas que dependem do pacote saltam-se nesse caso.
- **O IP Tailscale do servidor só muda se o servidor sair do tailnet e voltar a entrar,** numa reinstalação. Nesse caso, muda no inventário e, em cada Mac, no `/etc/hosts`, no `~/.ssh/config` e no Termius.
- **O Termius e o `~/.ssh/config` podem desencontrar-se.** O Termius não relê o ficheiro sozinho, por isso uma mudança no `~/.ssh/config` faz-se também no Termius.
- **As funções de IA do Termius:** ver nas definições se estão ligadas e o que enviam. O que aparece no terminal do servidor não deve sair para um serviço externo.
- **As atualizações do Tailscale:** o pacote vem de um repositório fora do Ubuntu. Fica com as atualizações automáticas da base completa, que estão fora desta fase.
- **Saídas novas do servidor:** a coordenação e os relays da Tailscale (TCP 443 e UDP) e o `pkgs.tailscale.com`. Já estão na tabela de saídas do plano geral; a firewall de saída (nftables) é de outra fase.

## Registo

**27/11, passo 1:**
- **(agente)** Escrito o `infra/tailscale/politica.hujson`.
- **(dono)** A política de antes está guardada em `infra/tailscale/copia_old.hujson`. Era a de omissão da Tailscale: todos com todos (`*` → `*`) e um bloco `"ssh"` para o Tailscale SSH entre os aparelhos do dono, em modo *check*. A nova não tem esse bloco, porque o Tailscale SSH não se usa.

**27/11, passo 2:**
- **(dono)** A chave pública do MacBook Pro chegou ao Mac mini por AirDrop.
- **(agente)** As duas chaves estão em `ansible/chaves/`, com o comentário trocado pelo nome do Mac:
  - `mac-mini.pub`: `SHA256:IEeYojxD9d1KE/mlDSXNnAYIE26EI+KdLOz8vMFvhQ4`;
  - `macbook-pro.pub`: `SHA256:uO+R6d37UzRPJwhguY0TXMQVI5nrqgyGOc3wpCzcdRE`.

**27/11, passo 3.2 (agente):**
- Tarefas novas no `base.yml`: as chaves, o `python3-debian`, o repositório, o pacote, o serviço e a regra do `ufw`.
- A chave de assinatura da Tailscale foi descarregada no Mac (`resolute.asc`, igual ao `resolute.gpg`) e está em `ansible/chaves/tailscale-apt.asc`. A impressão digital é `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868`.
- O `--syntax-check` passou. As coleções no Mac mini são `ansible.posix` 2.2.2 e `community.general` 13.5.0.

**12/12, passo 3.1 (só leituras, autorizado pelo dono):**
- **Chaves autorizadas:** só uma, a do Mac mini (`SHA256:IEeY…vhQ4`), com o email no comentário.
- **Pacotes:** o `python3-debian` 1.0.1ubuntu2 já está instalado. O `tailscale` ainda não é conhecido do apt.
- **`ufw`:** igual ao P2, com uma só regra: `22/tcp ALLOW IN 10.77.0.0/24`.

**12/12, passo 3.3 (`--check --diff`, autorizado pelo dono): `ok=20 changed=3 failed=0 skipped=2`.**
- Todas as tarefas da versão 1 deram `ok`.
- **As chaves:** na linha do Mac mini, só muda o comentário (do email para `mac-mini`). A do MacBook Pro é acrescentada.
- **O repositório da Tailscale** e a **regra do `ufw` na `tailscale0`** dão `changed`.
- O pacote e o serviço saltam-se em *check mode*, porque o repositório é novo.

**12/12, o dono adiou o P10:** "pq estamos falando de tailscale por agora? não quero misturar as coisas ainda. tailscale vem depois na fase dele."
- As leituras e o `--check` de cima foram corridos pelo agente por engano: tomou um "ok, qual é o next step agora?" como autorização para continuar o P10. Não mudaram nada no servidor.
- **Com o OK do dono, as cinco tarefas da Tailscale saíram do `base.yml`.** A das chaves dos dois Macs fica: não depende do Tailscale e serve a D2 da melhoria 10 da app ("os dois Macs com o mesmo poder sobre o servidor"). O `--syntax-check` passou.
- A melhoria 10 da app (D5 e passo 2 do P3) passa a correr o `base.yml` v2 só com as chaves.
- Não se sabe se a política nova foi guardada na consola do Tailscale (passo 1.4). Nenhum dos dois casos parte nada: os Macs falam entre si nas duas políticas, e o servidor não está no tailnet. Confirmar quando o P10 voltar.

**12/12, as chaves no servidor (dono, na instalação do zero da melhoria 10 da app).** O `base.yml` v2, só com a tarefa das chaves (sem o Tailscale), correu a partir do Mac mini depois de o servidor ser apagado, a sério e outra vez. As chaves do Mac mini e do MacBook Pro ficam no `authorized_keys` do `mciaramella`, e o SSH continua a entrar pela rede da bancada. A saída não ficou registada. Quando o P10 voltar, começa no passo 3: as tarefas da Tailscale voltam ao `base.yml` (de `ba58ab1`), porque o servidor ainda não tem o pacote nem a regra do `ufw`. Antes, confirmar o passo 1.2 (a política na consola). *Corrigido a 13/12: o registo dizia "no passo 4", por engano do agente.*

**13/12, passo 1.2 confirmado (dono).** A consola do Tailscale (*Access controls* → *Policies*) mostra as duas regras da política nova: `autogroup:member` → `autogroup:self` em todas as portas, e `autogroup:member` → `tag:loja` em `tcp:22` e `tcp:443`. A consola só aceita o `tag:loja` numa regra se ele estiver no `tagOwners`, por isso a política foi guardada inteira.

**13/12, o P10 volta (dono: "chegou a hora de começar a testar a sério o Tailscale").**
- **Passo 3.2 (agente):** as tarefas da Tailscale voltaram ao `base.yml` (o inverso de `636214e` nesse ficheiro). O
  `base.yml` ficou igual ao de antes de `636214e`, e o `--syntax-check` passou.
- **Passo 3.3 (agente, com o "go" do dono): `--check --diff`, `ok=20 changed=2 failed=0 skipped=2`.**
  - As chaves dos dois Macs e o `python3-debian` dão `ok` (já lá estão desde 12/12).
  - O repositório da Tailscale e a regra do `ufw` na `tailscale0` dão `changed`.
  - O pacote e o serviço saltam-se em *check mode*, porque o repositório é novo.
  - Tudo o resto dá `ok`, como o plano previa.
- **Passos 3.4 e 3.5 (dono):** o `base.yml` a sério e outra vez, a partir do Mac mini, com uma ligação SSH aberta ao
  lado. (O `PLAY RECAP` das duas corridas fica por anotar.)
- **Passo 4 (dono):** `sudo tailscale up --advertise-tags=tag:loja --accept-dns=false` no servidor, com o login no
  browser: `Success.`. **O IP Tailscale do servidor é `100.119.222.20`.** A impressão digital SSH do servidor, a
  conferir na primeira ligação pelo IP novo, é `SHA256:lD0cERH71LX5HEurmr/LaJgOiy4PLUV0mYxqZNm4uXY` (ED25519, a do
  `known_hosts` do Mac mini para `10.77.0.10`).
- **Achado:** no Mac mini, o Tailscale estava desligado ("Tailscale is stopped"). O CLI é a 1.106.3 e o serviço do
  Mac a 1.104.7 (só um aviso).
- **O primeiro SSH pelo Tailscale (dono, 13/12).** O dono tirou o Mac mini da rede da bancada (o cabo desligado,
  internet pela Wi-Fi de casa), para o teste não ir pela rede local. Ligou o Tailscale no Mac mini, e o
  `ssh mciaramella@100.119.222.20` entrou. O `tailscale status` do Mac mini mostra o `elitedeskserver` como
  `tagged-devices`, e o MacBook Pro offline há 9 dias.
  - **O Termius não ligou,** porque o host guardado aponta para o `10.77.0.10`, que fora da rede da bancada não se
    alcança. É o passo 8 (`loja` pelo Tailscale, `loja-rede` como reserva).
- **Passo 7 (dono, 13/12):** no `/etc/hosts` do Mac mini, a linha passou a `100.119.222.20  app.figaro.local`, com o
  `dscacheutil -flushcache` e o `killall -HUP mDNSResponder` a seguir. Fora da rede da bancada, a app tinha deixado de
  abrir, porque a linha apontava para o `10.77.0.10`.
  Depois da troca, o dono abriu `https://app.figaro.local` no Mac mini, fora da rede da bancada: "tudo ok!".
- **Passo 5 (agente, com o "go" do dono, 13/12):**
  - o `inventario/loja.yml` passou a `ansible_host: 100.119.222.20`, com a reserva (`-e ansible_host=10.77.0.10`) no
    comentário;
  - o comentário do `vault-pass.sh` passou a falar dos dois Macs;
  - o `known_hosts` do Mac mini já tinha o `100.119.222.20` com a impressão digital certa
    (`SHA256:lD0c…uXY`), aceite pelo dono no primeiro SSH.
  - Com o Mac mini fora da rede da bancada: `ansible loja -m ping` dá `pong`, e `ansible loja -b -a whoami` dá `root`.
- **Passo 8.1 no Mac mini (agente):** o `~/.ssh/config` ganhou `loja` (`100.119.222.20`), `loja-rede` (`10.77.0.10`) e
  `router` (`admin@10.77.0.1`), com o bloco do `github.com` como estava. O `ssh -G` confirma os três. Falta o Termius
  (8.2 a 8.4, dono).
- **Passo 8.2 a 8.4 no Mac mini (dono, 13/12):** o Termius ajustado ("já ajustei o termius!"): o host do servidor pelo
  `100.119.222.20`. O Mac mini fica completo; falta o MacBook Pro (passos 6 e 8).
- **Passos 6 e 8.1 no MacBook Pro (agente, a pedido do dono, 13/12):**
  - o Tailscale estava parado, como no Mac mini; o `tailscale up` ligou-o. O MacBook Pro é o `100.92.252.109` e vê o
    `elitedeskserver` e o Mac mini;
  - a impressão digital do servidor pelo `100.119.222.20` é a de cima (`SHA256:lD0c…uXY`). Entrou no `known_hosts`
    para o `100.119.222.20` e o `10.77.0.10`;
  - o `~/.ssh/config` ganhou o `loja`, o `loja-rede` e o `router`, iguais aos do Mac mini (cópia do antigo em
    `~/.ssh/config.bak-2026-12-13`). O `ssh loja` entra no servidor;
  - **6.1:** os repositórios estão em `~/projects/da_ciaramella`, e não em `~/business/da_ciaramella`. Em vez de os
    mudar de pasta, ficou uma ligação simbólica `~/business/da_ciaramella → ~/projects/da_ciaramella`, que é o caminho
    que o `construir.sh` espera;
  - **6.2:** `brew install ansible`: `ansible` 15.1.0, `ansible-core` 2.22.1, `community.docker` 5.4.1. O Mac mini
    tinha a 14.5.0 a 18/10: falta o `brew upgrade ansible` lá. O `zstd` já estava instalado;
  - **6.3:** o `docker buildx ls` mostra `linux/amd64`;
  - **6.5:** a raiz do Caddy (`Caddy Local Authority - 2026 ECC Root`) já estava no Porta-chaves (Sistema), de
    confiança, e valida a cadeia que o servidor serve no `100.119.222.20:443`.
  - **6.4 e 6.6 (dono):** a password do Vault no Porta-chaves (início de sessão; não passa pelas Chaves do iCloud,
    por isso não vinha do Mac mini) e a linha `100.119.222.20  app.figaro.local` no `/etc/hosts`.
  - **Aceitação no MacBook Pro (agente):** os dois ficheiros do Vault abrem, o `ansible loja -m ping` dá `pong`, o
    `ansible loja -b -a whoami` dá `root`, e o `curl https://app.figaro.local/health` dá `{"ok":true,"db":true}`.
  - Faltam: o `brew upgrade ansible` no Mac mini, o Termius no MacBook Pro (8.2 a 8.4) e o resto da aceitação (o
    deploy a partir do MacBook Pro e o ensaio no 5G).
