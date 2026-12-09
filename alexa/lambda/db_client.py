"""
Consultas (somente SELECT) da skill no schema tem_na_festa.

Regras iguais às do backend:
- registros com is_deletado = TRUE nunca aparecem;
- pedido "pendente" = AGUARDANDO_SINAL, CONFIRMADO, EM_PRODUCAO ou
  PRONTO_PARA_ENTREGA (rascunho não conta);
- valor pago = soma dos pagamentos com status CONFIRMADO.
"""

import os
import ssl

import pymysql

STATUS_PENDENTES = ("AGUARDANDO_SINAL", "CONFIRMADO", "EM_PRODUCAO", "PRONTO_PARA_ENTREGA")

_conexao = None
_senha = None


def _obter_senha():
    global _senha
    if _senha is None:
        if os.environ.get("DB_PASSWORD"):  # só para teste local
            _senha = os.environ["DB_PASSWORD"]
        else:
            import boto3  # já vem no runtime da Lambda
            from botocore.config import Config

            ssm = boto3.client("ssm", config=Config(connect_timeout=2, read_timeout=2, retries={"max_attempts": 1}))
            parametro = ssm.get_parameter(Name=os.environ["DB_PASSWORD_PARAM"], WithDecryption=True)
            _senha = parametro["Parameter"]["Value"]
    return _senha


def _conectar():
    global _conexao
    if _conexao is not None:
        try:
            _conexao.ping(reconnect=False)
            return _conexao
        except Exception:
            _conexao = None

    # TLS: exigido pelo caching_sha2_password do MySQL 8 sem libs extras.
    contexto = ssl.create_default_context()
    contexto.check_hostname = False
    contexto.verify_mode = ssl.CERT_NONE

    _conexao = pymysql.connect(
        host=os.environ["DB_HOST"],
        port=int(os.environ.get("DB_PORT", "3306")),
        user=os.environ["DB_USER"],
        password=_obter_senha(),
        database=os.environ["DB_NAME"],
        charset="utf8mb4",
        autocommit=True,
        connect_timeout=3,
        read_timeout=3,
        ssl=contexto,
        cursorclass=pymysql.cursors.DictCursor,
    )
    return _conexao


def _select(sql, parametros=()):
    with _conectar().cursor() as cursor:
        cursor.execute(sql, parametros)
        return cursor.fetchall()


def _marcadores(valores):
    return ", ".join(["%s"] * len(valores))


def usuarios_ativos():
    return _select(
        """
        SELECT u.nome, p.nome AS perfil
        FROM usuario u
        INNER JOIN perfil p ON p.id = u.perfil_id
        WHERE u.is_ativo = TRUE AND u.is_deletado = FALSE
        ORDER BY u.nome
        """
    )


def clientes_ativos():
    return _select(
        "SELECT nome FROM cliente WHERE is_ativo = TRUE AND is_deletado = FALSE ORDER BY nome"
    )


def buscar_clientes(nome):
    """Clientes cujo nome contém o texto falado, com contato e endereço principal."""
    termo = nome.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return _select(
        """
        SELECT c.id, c.nome, c.telefone, c.whatsapp,
               e.logradouro, e.numero, e.complemento, e.bairro, e.cidade, e.estado
        FROM cliente c
        LEFT JOIN endereco e ON e.id = c.endereco_id
        WHERE c.is_deletado = FALSE
          AND CONCAT(' ', c.nome, ' ') LIKE %s
        ORDER BY c.nome
        """,
        (f"% {termo} %",),
    )


def pedidos_pendentes(inicio=None, fim=None):
    """Pedidos pendentes; inicio e fim (date) filtram a data de entrega, inclusive."""
    sql = f"""
        SELECT p.id, p.data_entrega, p.status_producao, c.nome AS cliente
        FROM pedido p
        INNER JOIN cliente c ON c.id = p.cliente_id
        WHERE p.is_deletado = FALSE
          AND p.status_producao IN ({_marcadores(STATUS_PENDENTES)})
    """
    parametros = list(STATUS_PENDENTES)
    if inicio is not None:
        sql += " AND p.data_entrega >= %s"
        parametros.append(f"{inicio} 00:00:00")
    if fim is not None:
        sql += " AND p.data_entrega <= %s"
        parametros.append(f"{fim} 23:59:59")
    sql += " ORDER BY p.data_entrega"
    return _select(sql, parametros)


def pedidos_do_cliente(cliente_id):
    """Pedidos do cliente, com o total já pago (pagamentos confirmados)."""
    return _select(
        """
        SELECT p.id, p.data_entrega, p.status_producao, p.valor_total,
               COALESCE((SELECT SUM(g.valor) FROM pagamento g
                         WHERE g.pedido_id = p.id AND g.status_pagamento = 'CONFIRMADO'), 0) AS valor_pago
        FROM pedido p
        WHERE p.cliente_id = %s AND p.is_deletado = FALSE
        ORDER BY p.data_entrega DESC
        """,
        (cliente_id,),
    )


def itens_dos_pedidos(ids):
    if not ids:
        return {}
    linhas = _select(
        f"""
        SELECT i.pedido_id, i.quantidade, pr.nome
        FROM item_pedido i
        INNER JOIN produto pr ON pr.id = i.produto_id
        WHERE i.pedido_id IN ({_marcadores(ids)})
        ORDER BY i.pedido_id, i.id
        """,
        ids,
    )
    itens = {}
    for linha in linhas:
        itens.setdefault(linha["pedido_id"], []).append(f"{linha['quantidade']} {linha['nome']}")
    return itens


def faturamento():
    """Total dos pedidos válidos (sem rascunho e cancelado) e quanto já foi recebido."""
    status = STATUS_PENDENTES + ("ENTREGUE",)
    return _select(
        f"""
        SELECT COALESCE(SUM(p.valor_total), 0) AS vendido,
               COALESCE(SUM((SELECT SUM(g.valor) FROM pagamento g
                             WHERE g.pedido_id = p.id AND g.status_pagamento = 'CONFIRMADO')), 0) AS recebido
        FROM pedido p
        WHERE p.is_deletado = FALSE AND p.status_producao IN ({_marcadores(status)})
        """,
        status,
    )[0]
