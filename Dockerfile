FROM node:22.24.0-alpine AS build

WORKDIR /app

COPY Hannastiina_Node/package*.json ./Hannastiina_Node/
RUN npm ci --prefix Hannastiina_Node

COPY Hannastiina_React/package*.json ./Hannastiina_React/
RUN npm ci --prefix Hannastiina_React

COPY Hannastiina_Node ./Hannastiina_Node
COPY Hannastiina_React ./Hannastiina_React

RUN npm run build --prefix Hannastiina_React \
  && npm run build --prefix Hannastiina_Node

FROM node:22.24.0-alpine AS runtime

ENV NODE_ENV=production
ENV PORT=4000

RUN apk add --no-cache openssh-client bash netcat-openbsd

WORKDIR /app/Hannastiina_Node

COPY Hannastiina_Node/package*.json ./
RUN npm ci --omit=dev

COPY --from=build /app/Hannastiina_Node/build ./build

COPY xetnet_known_hosts /etc/ssh/xetnet_known_hosts
COPY docker-start.sh /app/docker-start.sh

RUN chmod +x /app/docker-start.sh

EXPOSE 4000

CMD ["/bin/bash", "/app/docker-start.sh"]