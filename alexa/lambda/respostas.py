"""Executa a consulta de cada ação e monta a frase falada."""

import db_client as db
from interpretador import limpar_nome
from periodo import interpretar_periodo, normalizar

MAXIMO_FALADO = 5

STATUS_FALADO = {
    "RASCUNHO": "em rascunho",
    "AGUARDANDO_SINAL": "aguardando o sinal",
    "CONFIRMADO": "confirmado",
    "EM_PRODUCAO": "em produção",
    "PRONTO_PARA_ENTREGA": "pronto para entrega",
    "ENTREGUE": "entregue",
    "CANCELADO": "cancelado",
}
MESES = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
         "agosto", "setembro", "outubro", "novembro", "dezembro"]


def _status(valor):
    return STATUS_FALADO.get(valor, valor.replace("_", " ").lower())


def _data(valor):
    return f"{valor.day} de {MESES[valor.month - 1]}"


def _reais(valor):
    centavos = round(float(valor) * 100)
    inteiro, resto = divmod(centavos, 100)
    texto = f"{inteiro} {'real' if inteiro == 1 else 'reais'}"
    return texto + (f" e {resto} centavos" if resto else "")


def _plural(n, singular, plural):
    return f"{n} {singular if n == 1 else plural}"


def _lista(nomes):
    if len(nomes) > 10:
        return ", ".join(nomes[:10]) + f" e mais {len(nomes) - 10}"
    return nomes[0] if len(nomes) == 1 else ", ".join(nomes[:-1]) + " e " + nomes[-1]


def _resto(total):
    return f" E mais {total - MAXIMO_FALADO}, que você pode ver no sistema." if total > MAXIMO_FALADO else ""


def usuarios_ativos():
    linhas = db.usuarios_ativos()
    if not linhas:
        return "Não há usuários ativos."
    nomes = [f"{l['nome']}, {l['perfil'].lower()}" for l in linhas]
    return f"Você tem {_plural(len(linhas), 'usuário ativo', 'usuários ativos')}: {'; '.join(nomes[:10])}."


def clientes_ativos():
    nomes = [l["nome"] for l in db.clientes_ativos()]
    if not nomes:
        return "Não há clientes ativos."
    return f"Você tem {_plural(len(nomes), 'cliente ativo', 'clientes ativos')}: {_lista(nomes)}."


def pedidos_pendentes(texto_periodo=""):
    periodo = interpretar_periodo(texto_periodo)
    if periodo is None:
        return "Não entendi o período. Diga, por exemplo: pedidos pendentes nos próximos 7 dias."
    inicio, fim, descricao = periodo
    pedidos = db.pedidos_pendentes(inicio, fim)
    if not pedidos:
        return f"Você não tem pedidos pendentes {descricao}."
    falados = pedidos[:MAXIMO_FALADO]
    itens = db.itens_dos_pedidos([p["id"] for p in falados])
    frases = [
        f"{p['cliente']}, {', '.join(itens.get(p['id'], ['sem itens']))}, "
        f"entrega em {_data(p['data_entrega'])}, {_status(p['status_producao'])}"
        for p in falados
    ]
    total = _plural(len(pedidos), "pedido pendente", "pedidos pendentes")
    return f"Você tem {total} {descricao}. " + ". ".join(frases) + "." + _resto(len(pedidos))


def _com_cliente(nome, montar):
    """Acha um único cliente pelo nome falado ou pede para especificar."""
    nome = limpar_nome(nome)
    if not nome:
        return "De qual cliente? Diga, por exemplo: qual o telefone da Maria."
    clientes = db.buscar_clientes(nome)
    exatos = [c for c in clientes if normalizar(c["nome"]) == normalizar(nome)]
    if len(exatos) == 1:
        clientes = exatos
    if not clientes:
        return f"Não encontrei nenhum cliente chamado {nome}."
    if len(clientes) > 1:
        return (f"Encontrei {len(clientes)} clientes com esse nome: {_lista([c['nome'] for c in clientes])}. "
                "Pergunte de novo com o nome completo.")
    return montar(clientes[0])


def status_cliente(nome):
    def montar(cliente):
        pedidos = db.pedidos_do_cliente(cliente["id"])
        if not pedidos:
            return f"{cliente['nome']} não tem pedidos."
        abertos = [p for p in pedidos if p["status_producao"] not in ("ENTREGUE", "CANCELADO")]
        if abertos:
            abertos.sort(key=lambda p: p["data_entrega"])
            inicio = f"{cliente['nome']} tem {_plural(len(abertos), 'pedido em aberto', 'pedidos em aberto')}. "
        else:
            abertos = pedidos[:1]
            inicio = f"{cliente['nome']} não tem pedidos em aberto. O último foi este: "
        falados = abertos[:MAXIMO_FALADO]
        itens = db.itens_dos_pedidos([p["id"] for p in falados])
        frases = [
            f"Pedido {p['id']}, {', '.join(itens.get(p['id'], ['sem itens']))}, "
            f"para {_data(p['data_entrega'])}, está {_status(p['status_producao'])}"
            for p in falados
        ]
        return inicio + ". ".join(frases) + "." + _resto(len(abertos))

    return _com_cliente(nome, montar)


def pagamento_cliente(nome):
    def montar(cliente):
        pedidos = [p for p in db.pedidos_do_cliente(cliente["id"])
                   if p["status_producao"] not in ("CANCELADO", "RASCUNHO")]
        if not pedidos:
            return f"{cliente['nome']} não tem pedidos para cobrar."
        devendo = sorted((p for p in pedidos if p["valor_total"] > p["valor_pago"]),
                         key=lambda p: p["data_entrega"])
        if not devendo:
            return f"{cliente['nome']} está com tudo pago."
        saldo = sum(p["valor_total"] - p["valor_pago"] for p in devendo)
        frases = []
        for p in devendo[:MAXIMO_FALADO]:
            situacao = "pago em parte" if p["valor_pago"] > 0 else "sem pagamento"
            frases.append(
                f"Pedido {p['id']}, de {_data(p['data_entrega'])}, {situacao}: pagou {_reais(p['valor_pago'])} "
                f"de {_reais(p['valor_total'])}"
            )
        return (f"{cliente['nome']} deve {_reais(saldo)}, em {_plural(len(devendo), 'pedido', 'pedidos')}. "
                + ". ".join(frases) + "." + _resto(len(devendo)))

    return _com_cliente(nome, montar)


def telefone(nome):
    def montar(cliente):
        numero = cliente["telefone"] or cliente["whatsapp"]
        if not numero:
            return f"{cliente['nome']} não tem telefone cadastrado."
        # Dígito a dígito, em grupos, para dar tempo de anotar.
        digitos = "".join(c for c in numero if c.isdigit())
        grupos = [digitos[:-8 - (len(digitos) >= 11)], digitos[-8 - (len(digitos) >= 11):-4], digitos[-4:]]
        falado = ", ".join(" ".join(g) for g in grupos if g)
        return f"O telefone de {cliente['nome']} é {falado}."

    return _com_cliente(nome, montar)


def endereco(nome):
    def montar(cliente):
        if not cliente["logradouro"]:
            return f"{cliente['nome']} não tem endereço cadastrado."
        partes = [cliente["logradouro"], f"número {cliente['numero']}", cliente["complemento"],
                  f"bairro {cliente['bairro']}", cliente["cidade"], cliente["estado"]]
        return f"O endereço de {cliente['nome']} é {', '.join(p for p in partes if p)}."

    return _com_cliente(nome, montar)


def faturamento():
    total = db.faturamento()
    return f"Seus pedidos somam {_reais(total['vendido'])}, e você já recebeu {_reais(total['recebido'])}."


def executar(acao, nome="", periodo=""):
    if acao == "PEDIDOS_PENDENTES":
        return pedidos_pendentes(periodo)
    por_nome = {"STATUS_CLIENTE": status_cliente, "PAGAMENTO_CLIENTE": pagamento_cliente,
                "TELEFONE": telefone, "ENDERECO": endereco}
    if acao in por_nome:
        return por_nome[acao](nome)
    return {"USUARIOS_ATIVOS": usuarios_ativos, "CLIENTES_ATIVOS": clientes_ativos,
            "FATURAMENTO": faturamento}[acao]()
