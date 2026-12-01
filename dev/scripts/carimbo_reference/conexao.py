# -*- coding: utf-8 -*-
"""
Conexão ao banco para homologa_oracle.py e mede_oracle.py, igual à do
run_tests.py: --user, --password, --dsn e --wallet, ou as variáveis
PLFPDF_USER, PLFPDF_PASSWORD e PLFPDF_DSN. Sem senha, ela é perguntada.

Para o Autonomous Database, aponte TNS_ADMIN (ou --wallet) para o diretório do
wallet; o alias (`devimesclaudo_high`) vem do tnsnames.ora.
"""
import getpass
import os


def argumentos(ap):
    """Acrescenta ao argparse as opções de conexão do run_tests.py."""
    ap.add_argument('--user', default=os.environ.get('PLFPDF_USER'))
    ap.add_argument('--password', default=None)
    ap.add_argument('--dsn', default=os.environ.get('PLFPDF_DSN'))
    ap.add_argument('--wallet', default=None, help='diretório do wallet (TNS_ADMIN)')


def fabrica(ap, args):
    """Confere os argumentos, resolve a senha uma vez e devolve quem conecta."""
    if not args.user or not args.dsn:
        ap.error('informe --user e --dsn (ou PLFPDF_USER e PLFPDF_DSN)')
    import oracledb
    if args.wallet:
        os.environ['TNS_ADMIN'] = args.wallet
    senha = args.password or os.environ.get('PLFPDF_PASSWORD')
    if not senha:
        senha = getpass.getpass('Senha de %s@%s: ' % (args.user, args.dsn))

    def conectar():
        return oracledb.connect(user=args.user, password=senha, dsn=args.dsn,
                                config_dir=os.environ.get('TNS_ADMIN'))
    return conectar


API = ('STAMPPDF', 'GETSTAMPINFO', 'VERIFYSTAMP')


def api_ausente(con):
    """O que falta no PL_FPDF instalado para o carimbo: [] se está tudo lá.

    Sem isso, um package anterior à HU-06 dá um ORA-06550 por cenário, e o
    motivo real -- o package do banco não é o do disco -- fica escondido.
    """
    with con.cursor() as cur:
        cur.execute("""select procedure_name from user_procedures
                        where object_name = 'PL_FPDF' and procedure_name in
                              ('STAMPPDF', 'GETSTAMPINFO', 'VERIFYSTAMP')""")
        tem = {r[0] for r in cur}
        cur.execute("""select count(*) from user_objects
                        where object_name in ('PL_FPDF', 'PL_FPDF_UTIL')
                          and object_type in ('PACKAGE', 'PACKAGE BODY')
                          and status = 'VALID'""")
        validos = cur.fetchone()[0]
    falta = [n for n in API if n not in tem]
    if validos != 4:
        falta.append('PL_FPDF e PL_FPDF_UTIL válidos')
    return falta
