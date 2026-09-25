# El contrato que agent-runner espera de cada repo: setup, check, preview.
#
# Este es Flutter, así que el run corre nativo en la MacBook y no en Docker:
# Android en contenedor es una imagen enorme y lenta, e iOS es imposible fuera
# de macOS.

.PHONY: setup check lint format preview

setup:
	flutter pub get

# La puerta que el agente tiene que pasar antes de entregar. El analizador
# está a cero avisos desde el 25/09/2026, así que cualquier aviso nuevo corta
# el paso: es más barato arreglarlo al introducirlo que acumularlo.
check:
	flutter analyze --fatal-infos
	@if [ -d test ]; then flutter test; \
	 else echo "Sin directorio test/: no hay nada que ejecutar. La puerta es floja."; fi

# Además del analizador, comprueba el formato de todo el repo. Hoy sale en rojo
# porque la mayoría de ficheros nunca pasó por el formateador.
lint:
	flutter analyze --fatal-infos
	dart format --set-exit-if-changed --output=none .

# Formatea sólo lo que has tocado tú. `dart format .` reescribiría 32 de los
# 35 ficheros del repo y convertiría cualquier cambio en un diff ilegible.
format:
	@git diff --name-only --diff-filter=ACM HEAD | grep '\.dart$$' | xargs -r dart format

# Subir a TestFlight o al track interno lleva firma, credenciales y varios
# minutos, y publicar en la tienda pasa por una revisión de días. Nada de eso
# es trabajo de un worker: se hace desde la máquina de release.
preview:
	@echo "Este repo no genera preview automático. El envío a TestFlight se lanza a mano."
