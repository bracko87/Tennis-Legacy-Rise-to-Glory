FROM node:22-bookworm-slim
WORKDIR /app
COPY --chown=node:node *.cjs ./
USER node
ENV NODE_ENV=production
CMD ["node", "live-worker.cjs", "run"]
