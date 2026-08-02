# El contrato que agent-runner espera de cada repo: setup, check, preview.
#
# Este es Flutter, así que el run corre nativo en la MacBook y no en Docker:
# Android en contenedor es una imagen enorme y lenta, e iOS es imposible fuera
# de macOS.

.PHONY: setup check lint format preview

setup:
	flutter pub get

# La puerta que el agente tiene que pasar antes de entregar.
#
# `--no-fatal-infos --no-fatal-warnings` no es dejadez: main arrastra 21
# avisos del analizador (16 info, 5 warning) desde antes de todo esto. Con la
# versión estricta, ningún run podría pasar nunca, y un agente al que se le
# pide ponerlo en verde acabará tocando veintiún sitios que no son su tarea.
# Lo que sí corta el paso es un error de verdad, que es lo que importa.
#
# Los tests se ejecutan sólo si existen. Hoy este repo no tiene ninguno, así
# que esta puerta es floja y conviene decirlo en voz alta. En cuanto alguien
# escriba el primero, `make check` se vuelve exigente sin tocar nada.
check:
	flutter analyze --no-fatal-infos --no-fatal-warnings
	@if [ -d test ]; then flutter test; \
	 else echo "Sin directorio test/: no hay nada que ejecutar. La puerta es floja."; fi

# La versión estricta, para mirarla a mano. Hoy sale en rojo.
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
