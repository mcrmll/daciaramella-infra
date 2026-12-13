#!/bin/sh
# Password do Vault, lida do Porta-chaves do Mac (Mac mini ou MacBook Pro; D18). Não guarda nada em disco.
# A entrada é criada pelo dono em cada Mac: no Mac mini no passo 4 do P1, no MacBook Pro no passo 6 do P10.
exec security find-generic-password -a daciaramella-infra -s ansible-vault -w
