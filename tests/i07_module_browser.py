"""I07 real compiled React, HTTP pilot, desktop/mobile and keyboard smoke."""
import json,os,subprocess,tempfile,time
from pathlib import Path
from playwright.sync_api import sync_playwright,expect
with tempfile.TemporaryDirectory(prefix='canone-i07-',dir='/tmp') as d:
    file=Path(d)/'tokens.json'
    env={**os.environ,'CANONE_SYNTHETIC_TEST_ONLY':'1'}
    server=subprocess.Popen(['node','tests/i07_module_browser_server.mjs',str(file)],env=env)
    try:
        for _ in range(100):
            if file.exists(): break
            if server.poll() is not None: raise RuntimeError('SERVER_FAILED')
            time.sleep(.1)
        info=json.loads(file.read_text())
        with sync_playwright() as p:
            browser=p.chromium.launch()
            for width in (1280,390):
                page=browser.new_page(viewport={'width':width,'height':844})
                errors=[]
                page.on('pageerror',lambda e: errors.append(str(e)))
                page.goto(info['url'])
                page.get_by_label('Token experimental').fill(info['token'])
                page.get_by_role('button',name='Conectar',exact=True).click()
                nav=page.get_by_role('navigation',name='Módulos educacionais')
                expect(nav.get_by_role('button')).to_have_count(26)
                for i in range(26):
                    button=nav.get_by_role('button').nth(i)
                    button.click()
                    expect(page.locator('section pre')).to_be_visible()
                    expect(button).to_be_enabled()
                    assert page.locator('section pre').inner_text().strip()
                nav.get_by_role('button',name='Calculadoras Contábeis',exact=True).click()
                page.get_by_label('Custo de aquisição (R$)').fill('10000')
                page.get_by_label('Valor residual (R$)').fill('2000')
                page.get_by_label('Vida útil (anos)').fill('4')
                page.get_by_role('button',name='Calcular',exact=True).click()
                expect(page.locator('section pre')).to_contain_text('"annualCents": 200000')
                page.get_by_label('Valor residual (R$)').fill('11000')
                page.get_by_role('button',name='Calcular',exact=True).click()
                expect(page.get_by_role('alert')).to_contain_text('Confira valor residual')
                nav.get_by_role('button',name='Matemática Financeira',exact=True).click()
                page.get_by_label('Capital inicial (R$)').fill('2000')
                page.get_by_label('Taxa por período (%)').fill('2')
                page.get_by_label('Número de períodos').fill('5')
                page.get_by_role('button',name='Calcular',exact=True).click()
                expect(page.locator('section pre')).to_contain_text('"totalCents": 220000')
                nav.get_by_role('button',name='Laboratório Contábil',exact=True).click()
                page.get_by_label('Valor do lançamento (R$)').fill('1000')
                page.get_by_role('button',name='Adicionar lançamento').click()
                page.get_by_label('Conta credora').select_option('sales')
                page.get_by_label('Valor do lançamento (R$)').fill('200')
                page.get_by_role('button',name='Adicionar lançamento').click()
                page.get_by_role('button',name='Processar lançamentos').click()
                expect(page.locator('section pre')).to_contain_text('"profit": 20000')
                expect(page.locator('section pre')).to_contain_text('"assets": 120000')
                expect(page.get_by_role('table',name='Balancete de verificação')).to_be_visible()
                nav.get_by_role('button',name='Simulados',exact=True).click()
                expect(page.get_by_role('group').first).to_be_visible()
                expect(page.get_by_role('button',name='Finalizar simulado')).to_be_disabled()
                bank=json.loads(Path('content/cfc/p0_original_question_bank_v2.json').read_text())
                for q in bank['questoes']:
                    group=page.get_by_role('group').nth(q['numero']-1)
                    radio=group.get_by_role('radio').nth('ABCD'.index(q['gabarito']))
                    radio.click()
                    expect(page.get_by_text(f"Respondidas: {q['numero']}/40",exact=True)).to_be_visible()
                    expect(nav.get_by_role('button').first).to_be_enabled()
                    expect(radio).to_be_checked()
                expect(page.get_by_text('Respondidas: 40/40')).to_be_visible()
                page.get_by_role('button',name='Finalizar simulado').click()
                expect(page.get_by_role('button',name='Consultar gabarito')).to_be_visible()
                expect(page.locator('section pre')).to_contain_text('"correct": 40')
                page.get_by_role('button',name='Consultar gabarito').click()
                expect(page.locator('section pre')).to_contain_text('"ordinal": 40')
                page.get_by_role('button',name='Revisar questão 1').click()
                expect(page.get_by_role('status')).to_have_text('Revisão registrada')
                assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
                page.get_by_label('Token experimental').focus()
                page.keyboard.press('Tab')
                expect(page.get_by_role('button',name='Conectar',exact=True)).to_be_focused()
                assert not errors,errors
                page.close()
            browser.close()
        print('PASS_I07_COMPILED_REACT_26_MODULES_DESKTOP_MOBILE_KEYBOARD')
    finally:
        server.terminate()
        try: server.wait(timeout=10)
        except subprocess.TimeoutExpired: server.kill();server.wait()
