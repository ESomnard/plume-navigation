FROM dart:stable AS build
WORKDIR /app
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN dart compile exe bin/server.dart -o /app/convoy

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /app/convoy /app/convoy
EXPOSE 8090
CMD ["/app/convoy"]
