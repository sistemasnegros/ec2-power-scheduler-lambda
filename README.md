# EC2 Power Lambda (Node.js)

Lambda para arrancar o detener instancias EC2 usando un input JSON con:

- `action`: `start` o `stop`
- `instanceIds`: arreglo de IDs de instancia

## Quick start

```bash
make install
cp .env.example .env
INSTANCE_IDS="i-0123456789abcdef0,i-0fedcba9876543210" make deploy
```

`build.sh` crea/actualiza:

- rol IAM de Lambda
- función Lambda
- rol IAM de EventBridge Scheduler
- schedules de encendido/apagado con `Input` JSON

Horarios configurados (Colombia):

- Encender: lunes-viernes 07:00 (`cron(0 7 ? * MON-FRI *)`)
- Apagar: lunes-viernes 18:00 (`cron(0 18 ? * MON-FRI *)`)
- Timezone: `America/Bogota`

## Input esperado por la Lambda

```json
{
  "action": "stop",
  "instanceIds": ["i-0123456789abcdef0", "i-0fedcba9876543210"]
}
```

## Variables principales

- `INSTANCE_IDS` (obligatoria): lista separada por coma
- `AWS_REGION` (default: `us-east-1`)
- `AWS_PROFILE` (default: `default`)
- `LAMBDA_NAME` (default: `ec2-power-controller`)

## Seguridad (importante)

- No subas `.env`, credenciales, llaves privadas ni archivos de `private/` o `internal/`.
- La policy IAM con `Resource: "*"` es base funcional; en producción restringe por recursos/tags.

## Estructura para uso público/privado

- `private/`: scripts locales, IDs reales, notas internas (ignorado por git)
- `internal/`: documentación interna operativa (ignorado por git)
- `.env`: variables locales privadas (ignorado por git)
- `.env.example`: plantilla pública sin secretos

## Documentación adicional

- Comandos CLI detallados: `docs/cli.md`
- Comandos rápidos locales: `Makefile`

## Respuestas de la Lambda

- `200`: solicitud enviada correctamente
- `400`: parámetros inválidos
- `500`: error interno
