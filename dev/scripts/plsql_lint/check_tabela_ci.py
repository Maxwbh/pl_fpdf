# -*- coding: utf-8 -*-
"""
A tabela de verificações do `MANUTENCAO.md` diz o que roda no CI. Confere se é verdade.

DOCUMENTO DE MANUTENÇÃO.

Por que existe
--------------
O `docs/MANUTENCAO.md` tem uma seção "O que cada verificação pega" que se
apresenta como o registro do que guarda o código. Até dezembro de 2026 ela
ficava no `docs/ROADMAP.md`, e este script se chamava `check_roadmap_ci.py`;
saiu de lá quando o roadmap passou a tratar só de planejamento. Na revisão de setembro de
2026 ela tinha **21 entradas no CI e 16 na tabela**: `check_escape_pdf`,
`check_heranca`, `check_lob_temp`, `check_undeclared` e `check_v_estatico`
rodavam a cada push e não constavam de lugar nenhum.

Isso é pior do que parece. Quem lê a tabela para saber se um defeito já tem
rede acredita que não tem, e escreve a verificação de novo — ou, o contrário,
remove um passo do CI achando que ninguém depende dele.

A deriva é silenciosa por construção: acrescentar um passo no `ci.yml` faz o
CI passar a guardar mais, e nada obriga a tabela a acompanhar. Nenhum teste
falha, nenhum lint acusa, e a distância só aparece quando alguém compara os
dois à mão — que foi como apareceu.

Como funciona
-------------
Extrai os nomes `check_*.py` citados nos workflows e os citados entre crases
**só na seção "O que cada verificação pega"** do `MANUTENCAO.md` — do título
dela até o próximo título de mesmo nível ou acima. O resto do arquivo não
conta: o histórico técnico cita verificações antigas e renomeadas, e lê-lo
deixaria uma menção histórica satisfazer o lint, ou um script já removido
parecer documentado. Compara os dois conjuntos **nos dois sentidos**:

- o que roda e não consta: a tabela promete menos do que existe;
- o que consta e não roda: a tabela promete uma rede que não está lá, que é o
  erro mais caro dos dois.

Uso:  python dev/scripts/plsql_lint/check_tabela_ci.py
"""
import glob
import io
import os
import re
import sys

RAIZ = os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.dirname(os.path.abspath(__file__)))))


def do_repo(*partes):
    return os.path.join(RAIZ, *partes)


def main():
    # Todos os workflows, e não só o ci.yml: a verificação de links externos
    # roda num workflow próprio, semanal, e continua sendo rede que a tabela
    # tem de registrar.
    ci = ''.join(io.open(w, encoding='utf-8').read() for w in sorted(
        glob.glob(do_repo('.github', 'workflows', '*.yml'))))
    texto = io.open(do_repo('docs', 'MANUTENCAO.md'), encoding='utf-8').read()
    m = re.search(r'^(#{2,3}) O que cada verificação pega\s*$', texto, re.M)
    if not m:
        print('docs/MANUTENCAO.md sem a seção "O que cada verificação pega" -- '
              'é ela que registra o que roda no CI')
        return 1
    nivel = len(m.group(1))
    fim = re.search(r'^#{1,%d} ' % nivel, texto[m.end():], re.M)
    tabela = texto[m.end():m.end() + fim.start()] if fim else texto[m.end():]

    no_ci = set(re.findall(r'check_[a-z_0-9]+\.py', ci))
    na_tabela = set(re.findall(r'`(check_[a-z_0-9]+\.py)`', tabela))

    faltam = sorted(no_ci - na_tabela)
    sobram = sorted(na_tabela - no_ci)

    if faltam or sobram:
        print('a tabela do MANUTENCAO.md não corresponde aos workflows:')
        for n in faltam:
            print(f'  {n}: roda no CI e NÃO está na tabela — quem ler a tabela '
                  f'vai achar que este defeito não tem rede')
        for n in sobram:
            print(f'  {n}: está na tabela e NÃO roda no CI — a tabela promete '
                  f'uma rede que não existe')
        return 1

    print(f'OK — as {len(no_ci)} verificações dos workflows estão todas na tabela '
          f'do MANUTENCAO.md, e a tabela não promete nenhuma a mais')
    return 0


if __name__ == '__main__':
    sys.exit(main())
